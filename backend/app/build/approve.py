"""M9: the owner's approval step for build-time summaries.

    python -m app.build.approve --filing ID [--section S] [--lang ko|en]
        [--edit-line N --text "..."] [--database-url URL]
    python -m app.build.approve --from-review DECISIONS --snapshot SNAPSHOT
        --snapshot-sha256 SHA --as-of DATE [--expect-cards N] [--apply] [--database-url URL]

Approving moves rows from ``staged.jsonl`` to ``approved.jsonl`` with ``review_state`` set to
``approved``; ``input_sha256`` and the provenance fields are kept, because the exporter checks
that key against the current source text, prompt, model and word lists. Each approved row also
records ``approved_sha256`` (:func:`app.build.model.approval_sha256` of the input key, language,
section and the exact lines approved), ``approved_at`` (UTC) and ``approved_via`` (``cli``, or
``review:<snapshot sha256>``), D118. The exporter and ``verify --release`` refuse a row whose
lines no longer give its ``approved_sha256``. Nothing is approved unless the owner runs this
command or marks Approve on the review page; agents and the model reviewer never approve
(D118 removed ``--all-reviewed``). A ``withheld`` row is never approved, and a row that holds
guard violations is refused.

The exporter ships a filing only when both languages of every required section are approved
(``app.build.export._summaries``), and it reports a duplicate (filing, language, section) as a
problem, so approving again replaces the approved row. Without ``--lang`` both languages of the
filing and section move together.

An edit replaces one line of one language and runs the language's lines through the same guard
the exporter runs (``summaries.guard_lines``) with the company's names and the filing's source
text (D111); on a violation nothing is written.

``--from-review`` records the owner's marks from the review page: ``SNAPSHOT`` is the frozen
set of cards the page showed (one JSON object per line, as the page's builder writes it), and
``DECISIONS`` is what the page saved (``snapshot_sha256`` and one mark per card). It approves
exactly the cards marked ``approve``; ``reject``, ``change`` and unmarked cards stay staged.
Before anything is written, every check must pass for every approved card, or nothing is
recorded:

- the snapshot file hashes to ``--snapshot-sha256`` (the reviewed set, pinned by the caller),
  and holds ``--expect-cards`` cards when that is given;
- neither file repeats a JSON key, so no mark or row hides behind a later one;
- the decisions file names that snapshot, and each mark carries its card's pair digest;
- each card's own two rows (the text the page showed) give the card's row SHA-256 values and
  pair digest;
- ``staged.jsonl`` holds exactly the card's two rows (ko and en), byte for byte as in the
  snapshot (row SHA-256 and pair digest), and each row may be approved (staged, no violations);
- the current source text, prompt, model and lexicon still give the input key the staged rows
  carry, read from the build database at ``--as-of``;
- with ``--apply``, no ``app.build.summaries generate`` run is active (it rewrites
  ``staged.jsonl`` from memory), and ``staged.jsonl``, read again just before the write, still
  holds the same rows.

Without ``--apply`` it is a dry run that writes nothing. ``--apply`` moves the rows, then checks
that ``approved.jsonl`` holds the reviewed rows, that no other approved row changed and that
``staged.jsonl`` no longer holds them.
"""

from __future__ import annotations

import argparse
import asyncio
import datetime
import hashlib
import json
import subprocess
import sys
from collections import Counter, defaultdict
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from app.build.export import _company_id, _filing_id
from app.build.model import (
    LANGS,
    BuildInput,
    annual_sections,
    annual_source_text,
    approval_sha256,
    event_source_text,
)
from app.build.summaries import (
    APPROVED_PATH,
    LINE_COUNT,
    STAGED_PATH,
    _dumps,
    company_names,
    guard_lines,
    read_jsonl,
    write_staged,
)
from app.llm.neutrality_guard import Source, summary_warnings

Row = dict[str, Any]
Key = tuple[str, str, str]  # (filing_id, lang, section)
NamesFor = Callable[[str], Sequence[str]]
SourceFor = Callable[[str, str], Source | None]  # (filing_id, section) -> the guard's source
# The (filing_id, section) pairs asked about -> the input key each needs today.
CurrentKeys = Callable[[set[tuple[str, str]]], Mapping[tuple[str, str], str]]
REVIEW_MARKS = ("approve", "reject", "change", None)


class ApproveError(Exception):
    """The request is refused; no file was changed."""


@dataclass
class ApproveResult:
    approved: list[Key] = field(default_factory=list)


def _key(row: Mapping[str, Any]) -> Key:
    return (row["filing_id"], row["lang"], row["section"])


def _lines(row: Mapping[str, Any]) -> list[str]:
    count = LINE_COUNT[row["section"]]
    return [line for line in (row["line1"], row["line2"], row["line3"])[:count] if line is not None]


def _refusal(row: Mapping[str, Any]) -> str | None:
    key = " ".join(_key(row))
    if row["review_state"] == "withheld":
        return f"{key} is withheld and is never approved"
    if row["review_state"] != "staged":
        return f"{key} is {row['review_state']}, not staged"
    if row.get("violations"):
        return f"{key} holds guard violations"
    return None


def _commit(
    staged_path: Path, approved_path: Path, staged: Iterable[Row], moved: Sequence[Row]
) -> ApproveResult:
    moving = {_key(row) for row in moved}
    kept_approved = [r for r in read_jsonl(approved_path) if _key(r) not in moving]
    # Approved first: a failure between the two writes leaves a row in both files, never in
    # neither.
    write_staged(approved_path, kept_approved + list(moved))
    write_staged(staged_path, [r for r in staged if _key(r) not in moving])
    return ApproveResult(sorted(moving))


def _now() -> str:
    return datetime.datetime.now(datetime.UTC).isoformat(timespec="seconds")


def row_approval_sha256(row: Mapping[str, Any]) -> str:
    """:func:`app.build.model.approval_sha256` of a summary row as it stands."""
    return approval_sha256(row["input_sha256"], row["lang"], row["section"],
                           row["line1"], row.get("line2"), row.get("line3"))  # fmt: skip


def approved_row(row: Row, via: str, at: str | None = None) -> Row:
    """``row`` approved: bound to its exact lines, with when and through what (D118)."""
    return {
        **row,
        "review_state": "approved",
        "approved_sha256": row_approval_sha256(row),
        "approved_at": at or _now(),
        "approved_via": via,
    }


def _violation_text(found: Sequence[Any]) -> str:
    return "; ".join(f"{v.rule_id} line {v.line_no} {v.token!r}" for v in found)


def _edited(
    row: Row, number: int, text: str, names: Sequence[str], source: Source | None = None
) -> Row:
    lines = _lines(row)
    if not 1 <= number <= len(lines):
        raise ApproveError(f"line {number} does not exist; {' '.join(_key(row))} has {len(lines)}")
    lines[number - 1] = text.strip()
    found = guard_lines(row["section"], row["lang"], lines, names, source)
    if found:
        raise ApproveError(f"edit refused, the guard found: {_violation_text(found)}")
    padded = lines + [None] * (3 - len(lines))
    return {
        **row,
        "line1": padded[0],
        "line2": padded[1],
        "line3": padded[2],
        "violations": [],
        "warnings": [
            {"rule_id": v.rule_id, "line_no": v.line_no, "token": v.token, "span": list(v.span)}
            for v in summary_warnings(lines, row["lang"])
        ],  # type: ignore[arg-type]
        "owner_edited": True,
    }


def approve_filing(
    staged_path: Path,
    approved_path: Path,
    filing_id: str,
    section: str | None = None,
    lang: str | None = None,
    edit: tuple[int, str] | None = None,
    names: NamesFor | None = None,
    sources: SourceFor | None = None,
) -> ApproveResult:
    staged = read_jsonl(staged_path)
    picked = [
        r
        for r in staged
        if r["filing_id"] == filing_id
        and section in (None, r["section"])
        and lang in (None, r["lang"])
    ]
    if not picked:
        raise ApproveError(
            f"no staged summary for {filing_id}"
            + (f" {section}" if section else "")
            + (f" {lang}" if lang else "")
        )
    sections = sorted({r["section"] for r in picked})
    if len(sections) > 1:
        raise ApproveError(
            f"{filing_id} has several sections ({', '.join(sections)}); pass --section"
        )
    for row in picked:
        reason = _refusal(row)
        if reason:
            raise ApproveError(reason)
    if edit is not None:
        if lang is None:
            raise ApproveError("an edit needs --lang")
        if names is None:
            raise ApproveError("an edit needs the company names to run the guard")
        source = sources(filing_id, picked[0]["section"]) if sources else None
        picked = [_edited(picked[0], edit[0], edit[1], names(filing_id), source)]
    at = _now()
    return _commit(staged_path, approved_path, staged, [approved_row(r, "cli", at) for r in picked])


def filing_names(data: BuildInput) -> dict[str, tuple[str, ...]]:
    """Filing id -> the company names the exporter passes to the guard."""
    by_company = company_names(data.companies)
    names = {}
    for event in data.events:
        names[_filing_id(event.regulator, event.filing_key)] = by_company.get(
            _company_id(event.regulator, event.company_key), ()
        )
    for filing in data.annual_filings:
        names[_filing_id(filing.regulator, filing.filing_key)] = by_company.get(
            _company_id(filing.regulator, filing.company_key), ()
        )
    return names


def filing_sources(data: BuildInput) -> dict[tuple[str, str], Source]:
    """(filing id, section) -> the title and source text the summary build guards with."""
    sources = {}
    for event in data.events:
        text = event_source_text(event)
        if text is not None:
            fid = _filing_id(event.regulator, event.filing_key)
            sources[(fid, "summary")] = Source(event.report_nm, text)
    for filing in data.annual_filings:
        fid = _filing_id(filing.regulator, filing.filing_key)
        for section in annual_sections(filing.regulator, filing.chunks):
            text = annual_source_text(filing, section)
            if text is not None:
                sources[(fid, section)] = Source(filing.title, text)
    return sources


def _database_guard(database_url: str | None) -> tuple[NamesFor, SourceFor]:
    from app.build.source import load_build_input

    if database_url is None:
        from app.config import get_settings

        database_url = get_settings().database_url
    data = asyncio.run(load_build_input(database_url))
    names = filing_names(data)
    sources = filing_sources(data)

    def names_for(filing_id: str) -> Sequence[str]:
        if filing_id not in names:
            raise ApproveError(f"{filing_id} is not in the build database; cannot run the guard")
        return names[filing_id]

    return names_for, lambda filing_id, section: sources.get((filing_id, section))


# -- the owner's review page --------------------------------------------------------------------


def _sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def row_sha256(row: Mapping[str, Any]) -> str:
    """A staged row exactly as ``write_staged`` stores it."""
    return _sha256(_dumps(row).encode("utf-8"))


def pair_digest(rows: Iterable[Mapping[str, Any]]) -> str:
    """The review page's digest of a card's two rows: what each mark is made on."""
    content = json.dumps(sorted(rows, key=lambda row: row["lang"]), sort_keys=True)
    return _sha256(content.encode())


def _no_repeated_keys(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    seen = Counter(key for key, _value in pairs)
    repeated = sorted(key for key, count in seen.items() if count > 1)
    if repeated:
        raise ApproveError(f"a JSON object repeats the key {', '.join(repeated)}")
    return dict(pairs)


def _strict_json(text: str, name: str) -> Any:
    """``text`` parsed, refusing any object that repeats a key (the last would win)."""
    try:
        return json.loads(text, object_pairs_hook=_no_repeated_keys)
    except ApproveError as exc:
        raise ApproveError(f"{name}: {exc}") from None


def _card_problems(card: Mapping[str, Any]) -> list[str]:
    """Problems with a card's own rows: they must be the text its hashes were made on."""
    name = card["card_id"]
    rows = card["rows"]
    if sorted(rows) != sorted(LANGS):
        return [f"{name}: the card holds {', '.join(sorted(rows))}, expected ko and en"]
    problems = [
        f"{name} {lang}: the card's row does not give its row SHA-256"
        for lang in LANGS
        if row_sha256(rows[lang]) != card["row_sha256"][lang]
    ]
    if pair_digest(rows.values()) != card["pair_digest"]:
        problems.append(f"{name}: the card's rows do not give its pair digest")
    return problems


@dataclass
class ReviewPlan:
    """What ``--from-review`` would record: the cards marked Approve, and every card's mark."""

    snapshot_sha256: str
    cards: int
    tally: Counter[str]
    picked: list[Mapping[str, Any]]


def plan_review(
    staged_path: Path,
    decisions_path: Path,
    snapshot_path: Path,
    snapshot_sha256: str,
    current_keys: CurrentKeys,
    expect_cards: int | None = None,
) -> ReviewPlan:
    """Every check of ``--from-review`` except the generator one; raises ApproveError naming
    each problem, and writes nothing."""
    snapshot = snapshot_path.read_bytes()
    if _sha256(snapshot) != snapshot_sha256:
        raise ApproveError(
            f"{snapshot_path.name} does not hash to the pinned snapshot {snapshot_sha256}; it "
            "changed since the review page was built"
        )
    cards: dict[str, Mapping[str, Any]] = {}
    for line in snapshot.decode("utf-8").splitlines():
        card = _strict_json(line, snapshot_path.name)
        if card["card_id"] in cards:
            raise ApproveError(f"the snapshot lists {card['card_id']} twice")
        cards[card["card_id"]] = card
    if expect_cards is not None and len(cards) != expect_cards:
        raise ApproveError(f"the snapshot has {len(cards)} cards, expected {expect_cards}")

    body = _strict_json(decisions_path.read_text(encoding="utf-8"), decisions_path.name)
    if body.get("snapshot_sha256") != snapshot_sha256:
        raise ApproveError(f"{decisions_path.name} was made against another snapshot")
    marks: dict[str, str | None] = {}
    for card_id, decision in body.get("decisions", {}).items():
        if card_id not in cards:
            raise ApproveError(f"{decisions_path.name} marks an unknown card {card_id}")
        if decision.get("mark") not in REVIEW_MARKS:
            raise ApproveError(f"bad mark {decision.get('mark')!r} for {card_id}")
        if decision.get("pair_digest") != cards[card_id]["pair_digest"]:
            raise ApproveError(f"{card_id}: the mark was made on different text (pair digest)")
        marks[card_id] = decision.get("mark")
    tally = Counter(marks.get(card_id) or "unmarked" for card_id in cards)
    picked = [cards[card_id] for card_id in sorted(cards) if marks.get(card_id) == "approve"]

    live: dict[tuple[str, str], list[Row]] = defaultdict(list)
    for row in read_jsonl(staged_path):
        live[row["filing_id"], row["section"]].append(row)
    problems = []
    for card in picked:
        name = card["card_id"]
        problems += _card_problems(card)
        rows = live.get((card["filing_id"], card["section"]), [])
        if sorted(r["lang"] for r in rows) != sorted(LANGS):
            problems.append(f"{name}: staged has {len(rows)} rows, expected ko and en")
            continue
        for row in rows:
            if row_sha256(row) != card["row_sha256"][row["lang"]]:
                problems.append(f"{name} {row['lang']}: the staged row changed since the review")
            reason = _refusal(row)
            if reason:
                problems.append(f"{name}: {reason}")
        if pair_digest(rows) != card["pair_digest"]:
            problems.append(f"{name}: the staged pair differs from the snapshot (pair digest)")
    if picked:
        now = current_keys({(c["filing_id"], c["section"]) for c in picked})
        for card in picked:
            key = now.get((card["filing_id"], card["section"]))
            if key is None:
                problems.append(f"{card['card_id']}: no longer a summary target")
            elif key != card["current_input_sha256"] or any(
                row["input_sha256"] != key
                for row in live.get((card["filing_id"], card["section"]), [])
            ):
                problems.append(f"{card['card_id']}: source, prompt, model or lexicon changed "
                                "since the review (stale)")  # fmt: skip
    if problems:
        raise ApproveError("the staged rows do not match the snapshot:\n  " + "\n  ".join(problems))
    return ReviewPlan(snapshot_sha256, len(cards), tally, picked)


def record_review(staged_path: Path, approved_path: Path, plan: ReviewPlan) -> ApproveResult:
    """Move the planned cards' rows to ``approved.jsonl`` in one write, then check the files.
    ``staged.jsonl`` is read again first; if a planned row changed since :func:`plan_review`,
    nothing is written."""
    if not plan.picked:
        return ApproveResult()
    approved_before = read_jsonl(approved_path)
    staged = read_jsonl(staged_path)
    by_key = {_key(row): row for row in staged}
    for card in plan.picked:
        for lang in LANGS:
            row = by_key.get((card["filing_id"], lang, card["section"]))
            if row is None or row_sha256(row) != card["row_sha256"][lang] or _refusal(row):
                raise ApproveError(f"{card['card_id']} {lang}: staged.jsonl changed after the "
                                   "checks; nothing was written")  # fmt: skip
    at = _now()
    via = f"review:{plan.snapshot_sha256}"
    moved = [approved_row(by_key[(card["filing_id"], lang, card["section"])], via, at)
             for card in plan.picked for lang in LANGS]  # fmt: skip
    result = _commit(staged_path, approved_path, staged, moved)

    moved_keys = set(result.approved)
    approved_after = {_key(row): row for row in read_jsonl(approved_path)}
    for card in plan.picked:
        for lang, row in card["rows"].items():
            if approved_after.get(_key(row)) != approved_row(row, via, at):
                raise ApproveError(f"{card['card_id']} {lang}: approved.jsonl does not hold the "
                                   "reviewed row")  # fmt: skip
    for row in approved_before:
        if _key(row) not in moved_keys and approved_after.get(_key(row)) != row:
            raise ApproveError(f"an unrelated approved row changed: {' '.join(_key(row))}")
    if any(_key(row) in moved_keys for row in read_jsonl(staged_path)):
        raise ApproveError("an approved row is still in staged.jsonl")
    return result


def generator_running() -> bool:
    found = subprocess.run(["pgrep", "-f", "app.build.summaries generate"],
                           capture_output=True, text=True)  # fmt: skip
    return bool(found.stdout.strip())


def _database_keys(database_url: str | None, as_of: datetime.date) -> CurrentKeys:
    """The input key each asked-for section needs today, from the build database."""

    def current_keys(wanted: set[tuple[str, str]]) -> dict[tuple[str, str], str]:
        from app.build.source import load_build_input
        from app.build.summaries import input_sha256, select_targets
        from app.build.templates import template_input_sha256
        from app.config import get_settings
        from app.llm.neutrality_guard import load_lexicon

        settings = get_settings()
        data = asyncio.run(load_build_input(database_url or settings.database_url))
        lexicon = load_lexicon().version
        keys = {}
        for target in select_targets(data, as_of):
            key = (target.filing_id, target.section)
            if key not in wanted:
                continue
            if target.template is not None:
                keys[key] = template_input_sha256(target.template, lexicon)
            elif target.source_text is not None:
                keys[key] = input_sha256(target.source_text, settings.llm_model, target.section)
        return keys

    return current_keys


def _run_review(args: argparse.Namespace) -> int:
    try:
        plan = plan_review(args.staged, args.from_review, args.snapshot, args.snapshot_sha256,
                           _database_keys(args.database_url, args.as_of),
                           args.expect_cards)  # fmt: skip
        tally = ", ".join(f"{mark} {plan.tally[mark]}"
                          for mark in ("approve", "reject", "change", "unmarked"))  # fmt: skip
        print(f"snapshot {plan.snapshot_sha256[:12]}: {plan.cards} cards; {tally}")
        for card in plan.picked:
            for lang in LANGS:
                print(f"  {'approve' if args.apply else 'would approve'} {card['filing_id']} "
                      f"{lang} {card['section']}")  # fmt: skip
        if not args.apply:
            print(f"dry run: every check passed; --apply would record {2 * len(plan.picked)} "
                  f"rows ({len(plan.picked)} pairs). Nothing written.")  # fmt: skip
            return 0
        if generator_running():
            raise ApproveError("a summaries generate run is active; wait for it to finish")
        result = record_review(args.staged, args.approved, plan)
    except ApproveError as exc:
        print(f"refused: {exc}", file=sys.stderr)
        return 1
    print(f"recorded and checked {len(result.approved)} approved rows ({len(plan.picked)} pairs) "
          f"-> {args.approved}")  # fmt: skip
    return 0


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="python -m app.build.approve",
        description="Approve staged summaries: move them to approved.jsonl.",
    )
    parser.add_argument("--filing", metavar="ID", help="filing id, such as dart:2025...")
    parser.add_argument("--section", help="needed when the filing has several staged sections")
    parser.add_argument("--lang", choices=LANGS, help="only this language")
    parser.add_argument("--edit-line", type=int, metavar="N", help="replace line N (needs --lang)")
    parser.add_argument("--text", help="the replacement line for --edit-line")
    parser.add_argument(
        "--from-review",
        type=Path,
        metavar="DECISIONS",
        help="record the Approve marks the review page saved in this file",
    )
    parser.add_argument("--snapshot", type=Path, help="the review page's snapshot.jsonl")
    parser.add_argument("--snapshot-sha256", help="the SHA-256 the reviewed snapshot must have")
    parser.add_argument("--expect-cards", type=int, help="the number of cards the page showed")
    parser.add_argument("--as-of", type=datetime.date.fromisoformat,
                        help="the summary loop's --as-of, for the stale check")  # fmt: skip
    parser.add_argument("--apply", action="store_true",
                        help="with --from-review: record; without it, a dry run")  # fmt: skip
    parser.add_argument("--database-url", help="for --edit-line and --from-review; "
                        "default: DATABASE_URL")  # fmt: skip
    parser.add_argument("--staged", type=Path, default=STAGED_PATH)
    parser.add_argument("--approved", type=Path, default=APPROVED_PATH)
    return parser


def run(argv: Sequence[str] | None = None) -> int:
    parser = _parser()
    args = parser.parse_args(argv)
    review_only = (args.snapshot, args.snapshot_sha256, args.expect_cards, args.as_of)
    if args.from_review is not None:
        if args.filing or args.section or args.lang or args.edit_line is not None:
            parser.error("--from-review takes no --filing, --section, --lang or --edit-line")
        if args.snapshot is None or args.snapshot_sha256 is None or args.as_of is None:
            parser.error("--from-review needs --snapshot, --snapshot-sha256 and --as-of")
        return _run_review(args)
    if args.apply or any(value is not None for value in review_only):
        parser.error("--snapshot, --snapshot-sha256, --expect-cards, --as-of and --apply go "
                     "with --from-review")  # fmt: skip
    if not args.filing:
        parser.error("give --filing ID or --from-review DECISIONS")
    if (args.edit_line is None) != (args.text is None):
        parser.error("--edit-line and --text go together")
    try:
        edit = None if args.edit_line is None else (args.edit_line, args.text)
        names, sources = _database_guard(args.database_url) if edit else (None, None)
        # A generate run rewrites staged.jsonl; approving during one can lose rows.
        if generator_running():
            raise ApproveError("a summaries generate run is active; wait for it to finish")
        result = approve_filing(
            args.staged, args.approved, args.filing, args.section, args.lang, edit, names,
            sources,
        )
    except ApproveError as exc:
        print(f"refused: {exc}", file=sys.stderr)
        return 1
    for filing_id, lang, section in result.approved:
        print(f"approved {filing_id} {lang} {section}")
    print(f"approved {len(result.approved)} rows -> {args.approved}")
    return 0


if __name__ == "__main__":
    sys.exit(run())
