"""Approved summaries ship: approved.jsonl -> source.read_summaries -> bundle -> verify --release."""

from __future__ import annotations

import asyncio
import dataclasses
import json
import sqlite3
from pathlib import Path
from types import SimpleNamespace

import pytest

from app.build import approve, export, faithfulness, source, summaries, verify
from app.build import model as summary_model
from app.build.model import (
    EVENT_PROMPT_VERSION,
    PROMPT_VERSION,
    BuildInput,
    summary_input_sha256,
)
from app.build.summaries import select_targets
from app.build.templates import TEMPLATE_MODEL, TEMPLATE_VERSION
from app.llm.neutrality_guard import load_lexicon
from tests.build_seed import AS_OF, PINNED_DIRS, supported_records
from tests.test_build_summaries import MODEL, _approve, _sourced


def _write_approved(path: Path, data: BuildInput, *, skip_state: bool = False) -> BuildInput:
    """Approve every target, write the rows as approved.jsonl, return ``data`` without them."""
    targets = select_targets(data, AS_OF)
    approved = _approve(data, targets)
    templated = {t.filing_id for t in targets if t.template is not None}
    rows = []
    for row in approved.summaries:
        # The versions the summary build records next to each row.
        record = {**dataclasses.asdict(row), "lexicon_version": load_lexicon().version,
                  "model": TEMPLATE_MODEL if row.filing_id in templated else MODEL,
                  "prompt_version": TEMPLATE_VERSION if row.filing_id in templated
                  else summaries.prompt_version(row.section)}  # fmt: skip
        if skip_state:
            record["review_state"] = "staged"
        rows.append(json.dumps(record, ensure_ascii=False))
    path.write_text("\n".join(rows) + "\n", encoding="utf-8")
    return dataclasses.replace(approved, summaries=())


def _run(data: BuildInput, path: Path, out: Path, *extra: str) -> int:
    """Export with a faithfulness report that supports every line of ``path`` (D101)."""
    report = path.with_name("faithfulness.jsonl")
    faithfulness.write_records(report, supported_records(source.read_summaries(path)))
    pinned = [arg for d in PINNED_DIRS for arg in ("--pinned", str(d))]
    args = ["--as-of", AS_OF.isoformat(), "--out", str(out), "--source-revision", "test",
            "--llm-model", MODEL, "--faithfulness", str(report), *pinned, *extra]  # fmt: skip
    return export.run(
        args,
        load=lambda _args: dataclasses.replace(data, summaries=tuple(source.read_summaries(path))),
    )


def test_the_exporters_default_prompt_version_is_the_summary_builds() -> None:
    assert export.DEFAULT_PROMPT_VERSION == PROMPT_VERSION == summaries.PROMPT_VERSION
    assert PROMPT_VERSION != "none"
    assert export.DEFAULT_EVENT_PROMPT_VERSION == EVENT_PROMPT_VERSION
    assert EVENT_PROMPT_VERSION == summaries.EVENT_PROMPT_VERSION != "none"


def test_an_event_prompt_version_change_keeps_the_annual_summaries(tmp_path) -> None:
    # D78: the event prompt is versioned apart, so only event summaries go stale.
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    out = tmp_path / "footnote.sqlite"
    assert _run(bare, path, out, "--allow-unapproved", "--event-prompt-version", "other") == 0
    report = json.loads((tmp_path / "footnote.report.json").read_text(encoding="utf-8"))
    stale = report["summaries"]["stale_approved_rows_skipped"]
    assert {item.split("/")[-1] for item in stale} == {"summary"}
    # The annual reports' approved sections still match and ship.
    with sqlite3.connect(out) as db:
        shipped = {row[0] for row in db.execute("SELECT section FROM filing_summaries")}
    assert {"one_line", "business"} <= shipped


def test_a_release_refuses_event_prompt_version_none(tmp_path, capsys) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    assert _run(bare, path, tmp_path / "f.sqlite", "--release", "--event-prompt-version",
                "none") == 1  # fmt: skip
    assert "release build refused: --event-prompt-version is 'none'" in capsys.readouterr().err


def test_a_missing_approved_file_means_no_approved_summaries(tmp_path) -> None:
    assert source.read_summaries(tmp_path / "absent.jsonl") == []


def test_only_approved_rows_are_read(tmp_path) -> None:
    data = _sourced()
    _write_approved(tmp_path / "approved.jsonl", data, skip_state=True)
    assert source.read_summaries(tmp_path / "approved.jsonl") == []


def test_the_default_path_is_the_summary_stores_approved_file(monkeypatch, tmp_path) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    _write_approved(path, data)
    monkeypatch.setattr(summaries, "APPROVED_PATH", path)
    assert len(source.read_summaries()) > 0


def test_a_bundle_from_an_approved_file_passes_release_verify(tmp_path, capsys) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    out = tmp_path / "footnote.sqlite"
    assert _run(bare, path, out, "--release") == 0  # the default prompt version, no flag
    # The faithfulness report built from approved.jsonl covers every line of the bundle. The
    # fixture's lines are the same for every filing, so the verdicts only warn here, and the
    # export took its source sentences from a report that supports every line.
    sources = {(t.filing_id, t.section): faithfulness.Source(t.source_text, t.template is not None)
               for t in select_targets(data, AS_OF) if t.source_text}  # fmt: skip
    rows = summaries.read_jsonl(path)
    report_path = tmp_path / "faithfulness.jsonl"
    faithfulness.write_records(report_path, faithfulness.check_rows(rows, sources))
    capsys.readouterr()
    assert (
        verify.main(
            [str(out), "--release", *[a for d in PINNED_DIRS for a in ("--pinned", str(d))],
             "--faithfulness", str(report_path), "--faithfulness-policy", "warn",
             "--approved", str(path)]
        )
        == 0
    )  # fmt: skip
    assert ", accepted 0, unchecked 0" in capsys.readouterr().out
    report = json.loads((tmp_path / "footnote.report.json").read_text(encoding="utf-8"))
    assert report["mode"] == "release"
    assert report["summaries"]["approved_rows"] > 0
    assert report["build_meta"]["prompt_version"] == PROMPT_VERSION


def test_a_stale_approved_row_fails_the_release_and_is_named(tmp_path, capsys) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    lines = path.read_text(encoding="utf-8").splitlines()
    stale = json.loads(lines[0])
    stale["input_sha256"] = "0" * 64
    lines[0] = json.dumps(stale, ensure_ascii=False)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    out = tmp_path / "footnote.sqlite"
    assert _run(bare, path, out, "--release") == 1
    assert not out.exists()
    err = capsys.readouterr().err
    assert f"{stale['filing_id']} {stale['lang']}/{stale['section']}" in err
    assert "do not match the current source text" in err


def test_a_reviewed_event_keeps_its_original_input_and_provenance(tmp_path, monkeypatch) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    target = next(t for t in select_targets(data, AS_OF) if t.section == "summary"
                  and t.source_text is not None)
    rows = summaries.read_jsonl(path)
    reviewed = [row for row in rows if row["filing_id"] == target.filing_id]
    original_en = next(row.copy() for row in reviewed if row["lang"] == "en")
    assert len(reviewed) == 2
    version = "codex-study-edition-2026-12-03"
    lexicon = load_lexicon().version
    for row in reviewed:
        row.update(
            model="codex",
            prompt_version=version,
            approved_via="review:" + "a" * 64,
            input_sha256=summary_input_sha256(target.source_text, "codex", "summary",
                                              version, lexicon),
        )
        row["approved_sha256"] = approve.row_approval_sha256(row)
    receipts = tmp_path / "receipts.json"
    approvals = {target.filing_id: {row["lang"]: row["approved_sha256"] for row in reviewed}}
    receipts.write_text(json.dumps({
        version: {
            "approved_via": reviewed[0]["approved_via"],
            "approvals": approvals,
            "lexicon_version": lexicon,
        },
    }))
    monkeypatch.setattr(summary_model, "REVIEWED_EVENT_RECEIPTS", receipts)
    summaries.write_staged(path, rows)
    plan, _ = asyncio.run(summaries.generate(
        None, [target], model=MODEL, approved_path=path,
        staged_path=tmp_path / "staged.jsonl", dry_run=True,
    ))
    assert plan.cached == 1 and not plan.planned and not plan.templated
    out = tmp_path / "footnote.sqlite"
    assert _run(bare, path, out, "--release") == 0
    with sqlite3.connect(out) as db:
        db.row_factory = sqlite3.Row
        shipped = list(db.execute("SELECT * FROM filing_summaries"))
        meta = db.execute("SELECT * FROM build_meta").fetchone()
        filings = {row["id"]: dict(row) for row in db.execute("SELECT * FROM filings")}
    assert verify.approval_problems(shipped, rows, meta, filings) == []
    misclassified = {**filings, target.filing_id: {**filings[target.filing_id],
                                                 "kind": "quarterly"}}
    assert any("does not match a review receipt" in p
               for p in verify.approval_problems(shipped, rows, meta, misclassified))
    if target.filing_id.startswith("dart:"):
        changed = {**filings, target.filing_id: {**filings[target.filing_id],
                                               "category": "unit_sales"}}
        assert verify.approval_problems(shipped, rows, meta, changed)
    mixed_rows = [original_en if row["filing_id"] == target.filing_id and row["lang"] == "en"
                  else row for row in rows]
    mixed_shipped = [dict(row) for row in shipped]
    for row in mixed_shipped:
        if row["filing_id"] == target.filing_id and row["lang"] == "en":
            row["input_sha256"] = original_en["input_sha256"]
    problems = verify.approval_problems(mixed_shipped, mixed_rows, meta, filings)
    assert any("both languages from the same reviewed edition" in p for p in problems)
    summaries.write_staged(path, mixed_rows)
    assert _run(bare, path, out, "--release") == 1
    assert _run(bare, path, out, "--release", "--llm-model", "codex",
                "--event-prompt-version", version) == 1
    reviewed[0]["lexicon_version"] = lexicon + 1
    summaries.write_staged(path, rows)
    assert verify.approval_problems(shipped, rows, meta, filings)
    assert _run(bare, path, out, "--release") == 1
    reviewed[0]["lexicon_version"] = lexicon
    relabeled = [
        {**row, "model": MODEL, "prompt_version": EVENT_PROMPT_VERSION}
        if row["filing_id"] == target.filing_id else row for row in rows
    ]
    assert verify.approval_problems(shipped, relabeled, meta, filings)
    with monkeypatch.context() as bumped:
        bumped.setattr(verify, "load_lexicon", lambda: SimpleNamespace(version=lexicon + 1))
        relabeled = [{**row, "lexicon_version":lexicon + 1} for row in rows]
        problems = verify.approval_problems(shipped, relabeled, meta, filings)
        assert any("does not match a review receipt" in p for p in problems)
    edited = [
        {**row, "line1": row["line1"] + " Edited."} if row is reviewed[0] else row for row in rows
    ]
    summaries.write_staged(path, edited)
    assert _run(bare, path, out, "--preview") == 1
    reviewed[0]["approved_via"] = "cli"
    problems = verify.approval_problems(shipped, rows, meta, filings)
    assert any(f"{reviewed[0]['lang']}/summary does not match a review receipt" in p
               for p in problems)
    summaries.write_staged(path, rows)
    assert _run(bare, path, out, "--release") == 1


def test_a_release_names_every_stale_row_not_just_the_first_ten(tmp_path, capsys) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
    for row in rows:
        row["input_sha256"] = "0" * 64
    path.write_text(
        "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8"
    )
    assert len(rows) > 10
    assert _run(bare, path, tmp_path / "footnote.sqlite", "--release") == 1
    err = capsys.readouterr().err
    for row in rows:
        assert f"{row['filing_id']} {row['lang']}/{row['section']}" in err


def test_a_development_build_leaves_stale_rows_out_and_reports_them(tmp_path) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    lines = path.read_text(encoding="utf-8").splitlines()
    stale = json.loads(lines[0])
    stale["input_sha256"] = "0" * 64
    lines[0] = json.dumps(stale, ensure_ascii=False)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    out = tmp_path / "footnote.sqlite"
    assert _run(bare, path, out, "--allow-unapproved") == 0
    report = json.loads((tmp_path / "footnote.report.json").read_text(encoding="utf-8"))
    assert report["mode"] == "development"
    assert (
        f"{stale['filing_id']} {stale['lang']}/{stale['section']}"
        in (report["summaries"]["stale_approved_rows_skipped"])
    )


@pytest.mark.parametrize("prompt_version", ["none"])
def test_a_release_still_refuses_prompt_version_none(tmp_path, prompt_version) -> None:
    data = _sourced()
    path = tmp_path / "approved.jsonl"
    bare = _write_approved(path, data)
    assert (
        _run(bare, path, tmp_path / "f.sqlite", "--release", "--prompt-version", prompt_version)
        == 1
    )
