"""Annual-report sections the owner excluded (D114): no summary ships for the section, the
filing and its figures stay in every bundle, and a release does not wait for the section."""

from __future__ import annotations

import dataclasses
import datetime
import json
from pathlib import Path

import pytest

from app.build import source, summaries
from app.build.export import build_bundle
from app.build.model import BuildError, BuildInput, ExcludedSection, required_summaries
from app.build.verify import check_bundle
from tests.build_seed import AS_OF, PINNED_DIRS, fixture_build_input
from tests.test_build_export import (
    RELEASE,
    _all_approved,
    _export,
    _faithfulness_dir,  # noqa: F401  (autouse fixture, see test_build_export.py)
    _no_event_cap,  # noqa: F401  (autouse fixture, see test_build_export.py)
    _options,
    _rows,
)
from tests.test_build_preview import PREVIEW

DECIDED = datetime.date(2026, 11, 29)
REASON = "Owner decision: this section ships without a summary."
DEVELOPMENT = ("--allow-unapproved", "--prompt-version", "v1")
MODES = (("release", RELEASE), ("preview", PREVIEW), ("development", DEVELOPMENT))


@pytest.fixture(scope="module")
def data() -> BuildInput:
    return fixture_build_input()


@pytest.fixture(scope="module")
def annual(data) -> str:
    """The annual report that needs summaries and has the most figures."""
    bundle = build_bundle(data, _options(), PINNED_DIRS)
    rows = bundle.rows["filings"]
    required = required_summaries((r[0], r[1], r[2], r[8], r[7]) for r in rows)
    ids = [r[0] for r in rows if r[2] == "annual" and r[0] in required]
    return max(ids, key=lambda i: sum(f[2] == i for f in bundle.rows["figures"]))


def _approved_except(data: BuildInput, *pairs: tuple[str, str]) -> BuildInput:
    """Every filing approved, less the summaries of ``pairs`` (filing id, section)."""
    approved = _all_approved(data, build_bundle(data, _options(), PINNED_DIRS))
    kept = tuple(s for s in approved.summaries if (s.filing_id, s.section) not in pairs)
    return dataclasses.replace(approved, summaries=kept)


def _excluding(data: BuildInput, *pairs: tuple[str, str]) -> BuildInput:
    entries = tuple(ExcludedSection(fid, section, DECIDED, REASON) for fid, section in pairs)
    return dataclasses.replace(data, excluded_sections=entries)


def _count(out: Path, table: str, column: str, filing_id: str, extra: str = "") -> int:
    query = f"SELECT count(*) FROM {table} WHERE {column} = '{filing_id}' {extra}"
    return _rows(out, query)[0][0]


def test_a_listed_section_ships_no_summary_and_does_not_block_the_release(
    data, annual, tmp_path, capsys
) -> None:
    # Approved rows for the section are in the input; the exclusion still keeps them out.
    approved = _approved_except(data)
    out = tmp_path / "footnote.sqlite"
    assert _export(_excluding(approved, (annual, "business")), out, *RELEASE) == 0
    assert _rows(out, "SELECT allow_unapproved, preview FROM build_meta") == [(0, 0)]
    assert _count(out, "filing_summaries", "filing_id", annual, "AND section = 'business'") == 0
    assert _count(out, "summary_sources", "filing_id", annual, "AND section = 'business'") == 0
    assert _count(out, "filing_summaries", "filing_id", annual, "AND section = 'one_line'") == 2
    report = json.loads(out.with_suffix(".report.json").read_text(encoding="utf-8"))
    assert report["owner_excluded_sections"] == {
        "count": 1,
        "sections": [{"id": annual, "section": "business", "decided_on": "2026-11-29",
                      "reason": REASON, "in_scope": True}],
    }  # fmt: skip
    assert report["summaries"]["filings_without_approved_summaries"] == []
    printed = capsys.readouterr().out
    assert (f"owner-excluded {annual} business (summary left out; decided 2026-11-29): "
            f"{REASON}") in printed  # fmt: skip

    # verify --release asks for the section unless it is given the same list.
    assert check_bundle(out, release=True, pinned_dirs=PINNED_DIRS,
                        excluded_sections={(annual, "business")}) == []  # fmt: skip
    problems = check_bundle(out, release=True, pinned_dirs=PINNED_DIRS)
    assert f"{annual}: no approved summary ko/business, en/business" in problems


def test_an_unlisted_withheld_section_still_blocks_the_release(
    data, annual, tmp_path, capsys
) -> None:
    withheld = _approved_except(data, (annual, "business"), (annual, "changes"))
    # Leaving out business does not excuse changes of the same report.
    out = tmp_path / "footnote.sqlite"
    assert _export(_excluding(withheld, (annual, "business")), out, *RELEASE) == 1
    err = capsys.readouterr().err
    assert "exported filings lack approved summaries" in err and annual in err
    assert not any(tmp_path.iterdir())
    assert _export(_excluding(withheld, (annual, "business"), (annual, "changes")),
                   out, *RELEASE) == 0  # fmt: skip


def test_an_annual_report_with_a_listed_section_is_never_dropped_whole(
    data, annual, tmp_path
) -> None:
    approved = _approved_except(data, (annual, "business"))
    expected_figures = sum(
        f[2] == annual for f in build_bundle(data, _options(), PINNED_DIRS).rows["figures"]
    )
    assert expected_figures > 0
    for name, extra in MODES:
        out = tmp_path / f"{name}.sqlite"
        assert _export(_excluding(approved, (annual, "business")), out, *extra) == 0, name
        assert _count(out, "filings", "id", annual) == 1, name
        assert _count(out, "figures", "filing_id", annual) == expected_figures, name
        assert _count(out, "filing_summaries", "filing_id", annual) > 0, name


@pytest.mark.parametrize("which", ["event", "unknown"])
def test_a_section_of_anything_but_an_annual_report_fails_loudly(
    data, tmp_path, capsys, which
) -> None:
    rows = build_bundle(data, _options(), PINNED_DIRS).rows["filings"]
    fid = next(r[0] for r in rows if r[2] == "event") if which == "event" else "sec:0000000000"
    for _, extra in MODES:
        out = tmp_path / "footnote.sqlite"
        assert _export(_excluding(data, (fid, "business")), out, *extra) == 1
        err = capsys.readouterr().err
        assert (f"FAIL {fid}: business listed as an owner-excluded section but not an annual "
                "filing in the build input") in err  # fmt: skip
        assert not any(tmp_path.iterdir())


def test_the_summary_loop_never_targets_a_listed_section(data, annual) -> None:
    targets = summaries.select_targets(data, AS_OF)
    assert (annual, "business") in {(t.filing_id, t.section) for t in targets}
    kept = summaries.select_targets(_excluding(data, (annual, "business")), AS_OF)
    assert kept == [t for t in targets if (t.filing_id, t.section) != (annual, "business")]


def test_the_tracked_list_holds_the_owner_decision_of_2026_11_29() -> None:
    entries = source.read_excluded_sections()
    assert source.EXCLUDED_SECTIONS_PATH.name == "excluded_sections.jsonl"
    assert [(e.filing_id, e.section, e.decided_on) for e in entries] == [
        ("sec:0000104169-26-000055", "business", DECIDED),
        ("sec:0000104169-26-000055", "risks", DECIDED),
        ("sec:0000909832-26-000093", "business", DECIDED),
        ("sec:0001193125-26-323660", "changes", DECIDED),
        ("sec:0001628280-26-003952", "business", DECIDED),
    ]
    assert all("D114" in e.reason for e in entries)
    # None of them is on the D109 list, which would drop the whole filing.
    assert not {e.filing_id for e in entries} & {e.filing_id for e in source.read_excluded()}


def test_a_missing_list_excludes_nothing(tmp_path) -> None:
    assert source.read_excluded_sections(tmp_path / "absent.jsonl") == []


ENTRY = {"filing_id": "sec:1", "section": "business", "decided_on": "2026-11-29", "reason": "x"}


@pytest.mark.parametrize(
    ("rows", "message"),
    [
        ([{k: v for k, v in ENTRY.items() if k != "section"}], "needs exactly"),
        ([{**ENTRY, "note": "y"}], "needs exactly"),
        ([{**ENTRY, "decided_on": "29 Nov"}], "is not an ISO date"),
        ([{**ENTRY, "reason": " "}], "non-empty reason"),
        ([{**ENTRY, "section": "summary"}], "is not an annual-report section"),
        ([ENTRY, ENTRY], "listed twice"),
    ],
    ids=["no-section", "extra-field", "bad-date", "blank-reason", "event-section", "duplicate"],
)
def test_a_malformed_list_fails_loudly(tmp_path, rows, message) -> None:
    path = tmp_path / "excluded_sections.jsonl"
    path.write_text("".join(json.dumps(r) + "\n" for r in rows), encoding="utf-8")
    with pytest.raises(BuildError, match=message):
        source.read_excluded_sections(path)
