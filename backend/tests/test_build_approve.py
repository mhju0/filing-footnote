"""M9 approve command: staged rows move to approved.jsonl only through the owner."""

from __future__ import annotations

import datetime
import hashlib
import json
import re

import pytest

from app.build import approve, summaries
from app.build.model import approval_sha256
from app.build.summaries import _dumps, read_approved, read_jsonl, write_staged
from app.llm.neutrality_guard import Source

FID = "dart:20260821000616"
OTHER = "dart:20260821000999"
NAMES = ("삼성전자", "SAMSUNG ELECTRONICS CO,.LTD")
KO = ["회사는 자기주식을 취득하기로 결정했다고 공시했어요",
      "회사는 임직원 주식보상에 쓰려고 자기주식을 취득한다고 밝혔어요",
      "회사는 장내 매수로 자기주식을 취득할 예정이라고 밝혔어요"]  # fmt: skip
EN = ["The company decided to repurchase its own shares.",
      "The company said it will use the shares for employee stock compensation.",
      "The company said it plans to acquire the shares on the exchange."]  # fmt: skip


def _row(fid=FID, lang="ko", state="staged", flags=(), violations=(), section="summary"):
    lines = KO if lang == "ko" else EN
    return {
        "filing_id": fid, "lang": lang, "section": section, "line1": lines[0],
        "line2": lines[1], "line3": lines[2], "review_state": state,
        "input_sha256": f"hash-{fid}-{section}", "violations": list(violations),
        "warnings": [], "reviewer_flags": None if flags is None else list(flags),
        "model": "m", "prompt_version": "p", "lexicon_version": 1,
    }  # fmt: skip


def _setup(tmp_path, rows):
    staged, approved = tmp_path / "staged.jsonl", tmp_path / "approved.jsonl"
    write_staged(staged, rows)
    return staged, approved


def _names(_filing_id):
    return NAMES


def test_approve_moves_both_rows_and_keeps_provenance(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en"), _row(OTHER)])
    result = approve.approve_filing(staged, approved, FID)
    assert result.approved == [(FID, "en", "summary"), (FID, "ko", "summary")]
    assert [r["filing_id"] for r in read_jsonl(staged)] == [OTHER]
    rows = read_jsonl(approved)
    assert {r["lang"] for r in rows} == {"ko", "en"}
    assert all(r["review_state"] == "approved" for r in rows)
    assert all(r["input_sha256"] == f"hash-{FID}-summary" for r in rows)
    assert all(r["model"] == "m" and r["prompt_version"] == "p" for r in rows)
    # The exporter's reader accepts them.
    assert len(read_approved(approved)) == 2


def test_a_withheld_row_is_refused_and_nothing_changes(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en", state="withheld")])
    before = staged.read_bytes()
    with pytest.raises(approve.ApproveError, match="withheld"):
        approve.approve_filing(staged, approved, FID)
    assert staged.read_bytes() == before
    assert not approved.exists()


def test_an_unknown_filing_is_refused(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row()])
    with pytest.raises(approve.ApproveError, match="no staged"):
        approve.approve_filing(staged, approved, "dart:nope")


def test_an_edit_replaces_the_line_and_is_approved(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    text = "회사는 자기주식을 장내에서 취득하기로 했다고 공시했어요"
    approve.approve_filing(staged, approved, FID, lang="ko", edit=(1, text), names=_names)
    ko = next(r for r in read_jsonl(approved) if r["lang"] == "ko")
    assert ko["line1"] == text and ko["line2"] == KO[1]
    assert ko["input_sha256"] == f"hash-{FID}-summary"
    assert [r["lang"] for r in read_jsonl(staged)] == ["en"]


def test_an_edit_with_a_digit_is_refused_and_files_are_unchanged(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    before = staged.read_bytes()
    with pytest.raises(approve.ApproveError, match="N1"):
        approve.approve_filing(staged, approved, FID, lang="ko",
                               edit=(1, "회사는 3주를 취득하기로 결정했어요"), names=_names)  # fmt: skip
    assert staged.read_bytes() == before
    assert not approved.exists()


def test_an_edit_is_guarded_with_the_filings_source(tmp_path) -> None:
    # D111: a label the source holds passes; the same edit without the source is refused.
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    text = "회사는 2026년 자기주식을 취득하기로 결정했다고 공시했어요"
    with pytest.raises(approve.ApproveError, match="N1"):
        approve.approve_filing(staged, approved, FID, lang="ko", edit=(1, text), names=_names)
    source = Source("주요사항보고서(자기주식취득결정)", "2026년 자기주식 취득 결정")
    seen = []

    def sources(filing_id, section):
        seen.append((filing_id, section))
        return source

    # With the source the label passes N1, and the summary is then under N3 dated_future on
    # every line: lines two and three state plans (려고, 취득한다고, 예정).
    with pytest.raises(approve.ApproveError) as refused:
        approve.approve_filing(staged, approved, FID, lang="ko", edit=(1, text), names=_names,
                               sources=sources)  # fmt: skip
    assert seen == [(FID, "summary")]
    assert "N1" not in str(refused.value)
    assert "N3 line 2" in str(refused.value) and "N3 line 3" in str(refused.value)
    plain = "회사는 2026년 자기주식 취득 결정을 공시했어요"
    staged, approved = _setup(tmp_path, [
        {**_row(lang="ko"), "line2": "회사는 취득 목적을 주식보상이라고 밝혔어요",
         "line3": "회사는 장내 매수로 취득했다고 밝혔어요"},
        _row(lang="en")])  # fmt: skip
    approve.approve_filing(staged, approved, FID, lang="ko", edit=(1, plain), names=_names,
                           sources=sources)  # fmt: skip
    assert next(r for r in read_jsonl(approved) if r["lang"] == "ko")["line1"] == plain


def test_filing_sources_match_what_the_summary_build_guards_with() -> None:
    from app.build.summaries import select_targets
    from tests.build_seed import AS_OF, fixture_build_input

    data = fixture_build_input()
    sources = approve.filing_sources(data)
    targets = [t for t in select_targets(data, AS_OF) if t.source is not None]
    assert targets
    for target in targets:
        assert sources[(target.filing_id, target.section)] == target.source


def test_an_edit_needs_a_language_and_a_valid_line(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    with pytest.raises(approve.ApproveError, match="--lang"):
        approve.approve_filing(staged, approved, FID, edit=(1, "x"), names=_names)
    with pytest.raises(approve.ApproveError, match="line"):
        approve.approve_filing(staged, approved, FID, lang="ko", edit=(4, "x"), names=_names)


def test_a_section_is_required_when_the_filing_has_several(tmp_path) -> None:
    rows = [_row(lang=lang, section=s) for lang in ("ko", "en") for s in ("one_line", "business")]
    staged, approved = _setup(tmp_path, rows)
    with pytest.raises(approve.ApproveError, match="--section"):
        approve.approve_filing(staged, approved, FID)
    approve.approve_filing(staged, approved, FID, section="business")
    assert {r["section"] for r in read_jsonl(approved)} == {"business"}
    assert {r["section"] for r in read_jsonl(staged)} == {"one_line"}


def test_approving_again_replaces_the_approved_row(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    old = {**_row(lang="ko", state="approved"), "input_sha256": "old"}
    write_staged(approved, [old])
    approve.approve_filing(staged, approved, FID)
    rows = read_jsonl(approved)
    assert len(rows) == 2
    assert next(r for r in rows if r["lang"] == "ko")["input_sha256"] != "old"


def test_nothing_approves_without_the_owner(tmp_path, capsys) -> None:
    # D118: --all-reviewed approved every clean, reviewed pair with no owner mark; it is gone.
    assert not hasattr(approve, "approve_all_reviewed")
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    before = staged.read_bytes()
    with pytest.raises(SystemExit) as stopped:
        approve.run(["--all-reviewed", "--staged", str(staged), "--approved", str(approved)])
    assert stopped.value.code == 2
    with pytest.raises(SystemExit):
        approve.run(["--staged", str(staged), "--approved", str(approved)])
    assert "give --filing ID or --from-review DECISIONS" in capsys.readouterr().err
    assert staged.read_bytes() == before and not approved.exists()


def test_one_filing_is_not_approved_while_summaries_are_generated(
    tmp_path, capsys, monkeypatch
) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    before = staged.read_bytes()
    monkeypatch.setattr(approve, "generator_running", lambda: True)
    args = ["--filing", FID, "--staged", str(staged), "--approved", str(approved)]
    assert approve.run(args) == 1
    assert "a summaries generate run is active" in capsys.readouterr().err
    assert staged.read_bytes() == before and not approved.exists()
    monkeypatch.setattr(approve, "generator_running", lambda: False)
    assert approve.run(args) == 0
    assert approved.exists()


def test_the_command_line_lists_what_it_approved(tmp_path, capsys, monkeypatch) -> None:
    monkeypatch.setattr(approve, "generator_running", lambda: False)
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    code = approve.run(["--filing", FID, "--staged", str(staged), "--approved", str(approved)])
    assert code == 0
    assert f"approved {FID} ko summary" in capsys.readouterr().out
    code = approve.run(["--filing", "dart:nope", "--staged", str(staged),
                        "--approved", str(approved)])  # fmt: skip
    assert code == 1


def test_an_approved_row_is_bound_to_its_lines(tmp_path) -> None:
    # D118: approved_sha256 covers the input key, language, section and the three lines.
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    approve.approve_filing(staged, approved, FID)
    for row in read_jsonl(approved):
        lines = KO if row["lang"] == "ko" else EN
        assert row["approved_sha256"] == approval_sha256(f"hash-{FID}-summary", row["lang"],
                                                         "summary", *lines)  # fmt: skip
        assert row["approved_via"] == "cli"
        assert datetime.datetime.fromisoformat(row["approved_at"]).tzinfo is not None
    assert {s.approved_sha256 for s in read_approved(approved)} == {
        r["approved_sha256"] for r in read_jsonl(approved)}  # fmt: skip


def test_an_edited_line_is_what_the_approval_binds(tmp_path) -> None:
    staged, approved = _setup(tmp_path, [_row(lang="ko"), _row(lang="en")])
    text = "회사는 자기주식을 장내에서 취득하기로 했다고 공시했어요"
    approve.approve_filing(staged, approved, FID, lang="ko", edit=(1, text), names=_names)
    ko = next(r for r in read_jsonl(approved) if r["lang"] == "ko")
    assert ko["approved_sha256"] == approval_sha256(f"hash-{FID}-summary", "ko", "summary",
                                                    text, KO[1], KO[2])  # fmt: skip
    assert ko["approved_sha256"] != approval_sha256(f"hash-{FID}-summary", "ko", "summary", *KO)


def test_the_default_paths_are_the_real_files() -> None:
    assert approve.STAGED_PATH == summaries.STAGED_PATH
    assert approve.APPROVED_PATH == summaries.APPROVED_PATH


# -- --from-review: the owner's marks from the review page ---------------------------------------


def _card(rows, current=None):
    first = rows[0]
    card_id = f"{first['filing_id']}|{first['section']}"
    return {
        "card_id": card_id, "filing_id": first["filing_id"], "section": first["section"],
        "company": NAMES[0],
        "current_input_sha256": current or first["input_sha256"],
        "rows": {r["lang"]: r for r in rows},
        "row_sha256": {r["lang"]: hashlib.sha256(_dumps(r).encode()).hexdigest() for r in rows},
        "pair_digest": hashlib.sha256(json.dumps(sorted(rows, key=lambda r: r["lang"]),
                                                 sort_keys=True).encode()).hexdigest(),
    }  # fmt: skip


class Review:
    """A staged file, the page's snapshot of it and the marks the page saved."""

    def __init__(self, tmp_path, marks, current=None):
        self.pairs = {fid: [_row(fid, "ko"), _row(fid, "en")] for fid in marks}
        self.staged, self.approved = _setup(
            tmp_path, [row for pair in self.pairs.values() for row in pair])
        self.cards = [_card(pair, (current or {}).get(fid)) for fid, pair in self.pairs.items()]
        self.snapshot = tmp_path / "snapshot.jsonl"
        self.snapshot.write_text("".join(json.dumps(c, ensure_ascii=False) + "\n"
                                         for c in self.cards), encoding="utf-8")  # fmt: skip
        self.sha = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        self.decisions = tmp_path / "decisions.json"
        self.save({c["card_id"]: {"mark": marks[c["filing_id"]], "note": "",
                                  "pair_digest": c["pair_digest"]}
                   for c in self.cards if marks[c["filing_id"]] is not None})  # fmt: skip

    def save(self, decisions, snapshot_sha256=None):
        body = {"snapshot_sha256": snapshot_sha256 or self.sha, "saved_at": "t",
                "decisions": decisions}  # fmt: skip
        self.decisions.write_text(json.dumps(body), encoding="utf-8")

    def keys(self, wanted):
        return {key: f"hash-{key[0]}-{key[1]}" for key in wanted}

    def plan(self, **kwargs):
        options = {"current_keys": self.keys, **kwargs}
        return approve.plan_review(self.staged, self.decisions, self.snapshot, self.sha, **options)

    def files(self):
        return (self.staged.read_bytes(), self.approved.read_bytes() if self.approved.exists()
                else None)  # fmt: skip


MARKS = {FID: "approve", OTHER: "reject", "dart:3": "change", "dart:4": None}


def test_a_review_records_only_the_cards_marked_approve(tmp_path) -> None:
    review = Review(tmp_path, MARKS)
    write_staged(review.approved, [_row("dart:9", "ko", state="approved")])
    unrelated = read_jsonl(review.approved)
    plan = review.plan(expect_cards=4)
    assert plan.tally == {"approve": 1, "reject": 1, "change": 1, "unmarked": 1}
    assert [c["card_id"] for c in plan.picked] == [f"{FID}|summary"]
    result = approve.record_review(review.staged, review.approved, plan)
    assert result.approved == [(FID, "en", "summary"), (FID, "ko", "summary")]
    rows = {(r["filing_id"], r["lang"]): r for r in read_jsonl(review.approved)}
    assert rows[("dart:9", "ko")] == unrelated[0]
    for lang, lines in (("ko", KO), ("en", EN)):
        row = rows[(FID, lang)]
        staged_row = next(r for r in review.pairs[FID] if r["lang"] == lang)
        assert {k: v for k, v in row.items() if not k.startswith("approved_")} == {
            **staged_row, "review_state": "approved"}  # fmt: skip
        assert row["approved_sha256"] == approval_sha256(f"hash-{FID}-summary", lang, "summary",
                                                         *lines)  # fmt: skip
        assert row["approved_via"] == f"review:{review.sha}"
    left = {r["filing_id"] for r in read_jsonl(review.staged)}
    assert left == {OTHER, "dart:3", "dart:4"}


def _staged_changed(review):
    rows = read_jsonl(review.staged)
    rows[0] = {**rows[0], "line2": "회사는 다른 문장을 밝혔어요"}
    write_staged(review.staged, rows)


def _other_snapshot(review):
    review.save(json.loads(review.decisions.read_text())["decisions"], "0" * 64)


def _other_text(review):
    decisions = json.loads(review.decisions.read_text())["decisions"]
    decisions[f"{FID}|summary"]["pair_digest"] = "0" * 64
    review.save(decisions)


def _one_row_gone(review):
    write_staged(review.staged, [r for r in read_jsonl(review.staged)
                                 if (r["filing_id"], r["lang"]) != (FID, "en")])  # fmt: skip


def _withheld(review):
    rows = read_jsonl(review.staged)
    for row in rows:
        row["review_state"] = "withheld" if row["filing_id"] == FID else row["review_state"]
    write_staged(review.staged, rows)


def _unknown_card(review):
    decisions = json.loads(review.decisions.read_text())["decisions"]
    decisions["dart:nope|summary"] = {"mark": "approve", "pair_digest": "x"}
    review.save(decisions)


@pytest.mark.parametrize(
    ("spoil", "kwargs", "message"),
    [
        (None, {"expect_cards": 3}, "the snapshot has 4 cards, expected 3"),
        (lambda r: r.snapshot.write_text("", encoding="utf-8"), {}, "pinned snapshot"),
        (_other_snapshot, {}, "made against another snapshot"),
        (_other_text, {}, "the mark was made on different text"),
        (_unknown_card, {}, "unknown card"),
        (_staged_changed, {}, "the staged row changed since the review"),
        (_one_row_gone, {}, "staged has 1 rows, expected ko and en"),
        (_withheld, {}, "withheld"),
        (None, {"current_keys": lambda wanted: {k: "new" for k in wanted}}, "(stale)"),
        (None, {"current_keys": lambda wanted: {}}, "no longer a summary target"),
    ],
)
def test_a_review_that_does_not_match_records_nothing(tmp_path, spoil, kwargs, message) -> None:
    review = Review(tmp_path, MARKS)
    if spoil is not None:
        spoil(review)
    before = review.files()
    with pytest.raises(approve.ApproveError, match=re.escape(message)):
        review.plan(**kwargs)
    assert review.files() == before


def test_a_snapshot_built_on_a_stale_key_records_nothing(tmp_path) -> None:
    # The page showed a key the source no longer gives, even if the rows still carry it.
    review = Review(tmp_path, MARKS, current={FID: "older"})
    with pytest.raises(approve.ApproveError, match="stale"):
        review.plan()


def _repin(review, cards):
    """Write ``cards`` as the snapshot, pin it and save the same marks against it."""
    review.snapshot.write_text("".join(json.dumps(c, ensure_ascii=False) + "\n"
                                       for c in cards), encoding="utf-8")  # fmt: skip
    review.sha = hashlib.sha256(review.snapshot.read_bytes()).hexdigest()
    review.save(json.loads(review.decisions.read_text())["decisions"])


def test_a_card_whose_rows_are_not_its_hashes_records_nothing(tmp_path) -> None:
    # The page shows card["rows"]; the hashes were made on the live rows. The owner saw other
    # text than the one that would be approved, so nothing is written.
    review = Review(tmp_path, MARKS)
    cards = [dict(c) for c in review.cards]
    card = next(c for c in cards if c["filing_id"] == FID)
    card["rows"] = {**card["rows"], "ko": {**card["rows"]["ko"], "line2": "회사는 다른 문장을 밝혔어요"}}
    _repin(review, cards)
    before = review.files()
    with pytest.raises(approve.ApproveError) as refused:
        review.plan()
    assert "the card's row does not give its row SHA-256" in str(refused.value)
    assert "the card's rows do not give its pair digest" in str(refused.value)
    assert review.files() == before


def test_staged_rows_that_change_after_the_checks_record_nothing(tmp_path) -> None:
    review = Review(tmp_path, MARKS)
    write_staged(review.approved, [_row("dart:9", "ko", state="approved")])
    plan = review.plan()
    _staged_changed(review)  # e.g. a generator run that started after the checks
    before = review.files()
    with pytest.raises(approve.ApproveError, match="staged.jsonl changed after the checks"):
        approve.record_review(review.staged, review.approved, plan)
    assert review.files() == before


@pytest.mark.parametrize("where", ["decisions", "snapshot"])
def test_a_repeated_json_key_records_nothing(tmp_path, where) -> None:
    # json.loads keeps the last of two equal keys: a reject followed by an approve would approve.
    review = Review(tmp_path, MARKS)
    card = f"{FID}|summary"
    digest = review.cards[0]["pair_digest"]
    if where == "decisions":
        review.decisions.write_text(
            f'{{"snapshot_sha256": "{review.sha}", "decisions": {{'
            f'"{card}": {{"mark": "reject", "pair_digest": "{digest}"}}, '
            f'"{card}": {{"mark": "approve", "pair_digest": "{digest}"}}}}}}', encoding="utf-8")
    else:
        lines = review.snapshot.read_text(encoding="utf-8").splitlines()
        lines[0] = lines[0][:-1] + ', "section": "summary"}'
        review.snapshot.write_text("\n".join(lines) + "\n", encoding="utf-8")
        review.sha = hashlib.sha256(review.snapshot.read_bytes()).hexdigest()
        review.save(json.loads(review.decisions.read_text())["decisions"])
    before = review.files()
    with pytest.raises(approve.ApproveError, match="repeats the key"):
        review.plan()
    assert review.files() == before


def test_the_review_command_is_a_dry_run_until_apply(tmp_path, capsys, monkeypatch) -> None:
    review = Review(tmp_path, MARKS)
    monkeypatch.setattr(approve, "_database_keys", lambda url, as_of: review.keys)
    running = []
    monkeypatch.setattr(approve, "generator_running", lambda: bool(running))
    args = ["--from-review", str(review.decisions), "--snapshot", str(review.snapshot),
            "--snapshot-sha256", review.sha, "--as-of", "2026-11-29", "--expect-cards", "4",
            "--staged", str(review.staged), "--approved", str(review.approved)]  # fmt: skip
    before = review.files()
    assert approve.run(args) == 0
    out = capsys.readouterr().out
    assert "4 cards; approve 1, reject 1, change 1, unmarked 1" in out
    assert f"would approve {FID} ko summary" in out and "Nothing written." in out
    assert review.files() == before
    running.append(True)
    assert approve.run([*args, "--apply"]) == 1
    assert "a summaries generate run is active" in capsys.readouterr().err
    assert review.files() == before
    running.clear()
    assert approve.run([*args, "--apply"]) == 0
    assert "recorded and checked 2 approved rows (1 pairs)" in capsys.readouterr().out
    assert {r["filing_id"] for r in read_jsonl(review.approved)} == {FID}


@pytest.mark.parametrize(
    "argv",
    [
        ["--from-review", "d.json", "--snapshot", "s.jsonl", "--as-of", "2026-11-29"],
        ["--from-review", "d.json", "--snapshot", "s", "--snapshot-sha256", "x",
         "--as-of", "2026-11-29", "--filing", FID],
        ["--filing", FID, "--apply"],
        ["--filing", FID, "--snapshot", "s.jsonl"],
    ],
)  # fmt: skip
def test_review_flags_go_only_with_from_review(argv) -> None:
    with pytest.raises(SystemExit) as stopped:
        approve.run(argv)
    assert stopped.value.code == 2
