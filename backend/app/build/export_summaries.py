"""Select approved bilingual summaries and attach checked source sentences."""

from __future__ import annotations

from collections import defaultdict

from app.build import faithfulness
from app.build.export_state import _Build, _filing_id
from app.build.model import (
    LANGS,
    REVIEWED_EVENT_MODEL,
    SUMMARY_SECTIONS,
    SummaryRow,
    annual_sections,
    annual_source_text,
    approval_sha256,
    event_source_text,
    is_reviewed_event_approval,
    is_reviewed_event_edition,
    required_summaries,
    reviewed_event_pair_input_sha256,
    summary_input_sha256,
)
from app.build.templates import event_summary_key, template_category
from app.build.verify import (
    cited_source,
    summary_problems,
)
from app.llm.neutrality_guard import Source, load_lexicon


def current_input_sha256(build: _Build, filing_id: str, section: str) -> str | None:
    """The key a summary of this filing and section has now (the summary build's cache key,
    :func:`app.build.model.summary_input_sha256`, or the template's for a templated event,
    :func:`app.build.templates.event_summary_key`), or None when there is no source text."""
    if build.filing_kinds[filing_id] == "event":
        event = build.events[filing_id]
        return event_summary_key(event, event_source_text(event), build.options.llm_model,
                                 build.options.event_prompt_version,
                                 load_lexicon().version)  # fmt: skip
    source = annual_source_text(build.annual[filing_id].filing, section)
    if source is None:
        return None
    return summary_input_sha256(source, build.options.llm_model, section,
                                build.options.prompt_version, load_lexicon().version)  # fmt: skip


def guard_source(build: _Build, filing_id: str, section: str) -> Source | None:
    """The title and source text the summary build guarded this filing and section with
    (D111), or None when there is no source text."""
    if build.filing_kinds[filing_id] == "event":
        event = build.events[filing_id]
        text = event_source_text(event)
        return None if text is None else Source(event.report_nm, text)
    filing = build.annual[filing_id].filing
    text = annual_source_text(filing, section)
    return None if text is None else Source(filing.title, text)


def _reviewed_event_keys(build: _Build) -> dict[tuple[str, str], str]:
    reviewed: dict[tuple[str, str], list[SummaryRow]] = defaultdict(list)
    for row in build.data.summaries:
        if (row.model == REVIEWED_EVENT_MODEL and row.review_state == "approved"
                and build.filing_kinds.get(row.filing_id) == "event"):
            reviewed[(row.filing_id, row.section)].append(row)
    keys = {}
    for pair, rows in reviewed.items():
        event = build.events[pair[0]]
        key = reviewed_event_pair_input_sha256(
            rows, event_source_text(event), load_lexicon().version,
            template_category=template_category(event.regulator, event.category),
        )
        if key is not None:
            keys[pair] = key
    return keys


def _summaries(build: _Build, company_rows: list[tuple]) -> list[tuple]:
    names = {row[0]: [row[3], row[4]] for row in company_rows}
    left_out = _owner_excluded_sections(build)
    rows = []
    approved: set[tuple[str, str, str]] = set()
    not_approved = 0
    stale: list[str] = []
    unbound: list[str] = []
    reviewed = _reviewed_event_keys(build)
    for summary in sorted(
        build.data.summaries, key=lambda s: (s.filing_id, s.lang, s.section, s.review_state)
    ):
        kind = build.filing_kinds.get(summary.filing_id)
        if kind is None or (summary.filing_id, summary.section) in left_out:
            continue
        if summary.lang not in LANGS or summary.section not in SUMMARY_SECTIONS[kind]:
            build.problems.append(
                f"{summary.filing_id}: summary {summary.lang}/{summary.section} not allowed"
            )
            continue
        if summary.review_state != "approved":
            not_approved += 1
            continue
        key = (summary.filing_id, summary.lang, summary.section)
        reviewed_edition = is_reviewed_event_edition(summary.model, summary.prompt_version)
        if reviewed_edition:
            current = reviewed.get((summary.filing_id, summary.section))
        else:
            current = current_input_sha256(build, summary.filing_id, summary.section)
        bound = summary.approved_sha256 == approval_sha256(
            summary.input_sha256, summary.lang, summary.section,
            summary.line1, summary.line2, summary.line3,
        )
        if reviewed_edition and bound:
            bound = is_reviewed_event_approval(
                summary.filing_id, summary.lang, summary.approved_sha256
            )
        if summary.input_sha256 != current and (not reviewed_edition or bound):
            # Preview may omit stale approvals. An edited reviewed pair fails the binding check.
            stale.append(f"{summary.filing_id} {summary.lang}/{summary.section}")
            continue
        if not bound:
            # Not the lines the owner approved, or no approval hash at all: never shipped.
            unbound.append(f"{summary.filing_id} {summary.lang}/{summary.section}")
            continue
        if key in approved:
            build.problems.append(f"{summary.filing_id}: duplicate summary {key[1]}/{key[2]}")
            continue
        approved.add(key)
        lines = (summary.line1, summary.line2, summary.line3)
        build.problems += summary_problems(
            summary.filing_id, summary.lang, summary.section, lines,
            names.get(build.filing_company[summary.filing_id], []),
            guard_source(build, summary.filing_id, summary.section),
        )  # fmt: skip
        rows.append(
            (summary.filing_id, summary.lang, summary.section, *lines, "approved",
             summary.input_sha256)
        )  # fmt: skip
    rows = _summary_sources(build, rows, approved)
    # The bundle keeps only the title and cited excerpts, and verify guards with those (D111):
    # check them here too, so the export refuses what verify would.
    excerpts: dict[tuple[str, str], list[str]] = defaultdict(list)
    for source_row in build.sources:
        if source_row[6]:
            excerpts[(source_row[0], source_row[2])].append(source_row[6])
    reported = set(build.problems)
    for row in rows:
        filing_id, lang, section = row[:3]
        cited = cited_source(build.filings[filing_id][6], excerpts[(filing_id, section)])
        for problem in summary_problems(
            filing_id, lang, section, row[3:6],
            names.get(build.filing_company[filing_id], []), cited,
        ):  # fmt: skip
            if problem not in reported:
                reported.add(problem)
                build.problems.append(problem)
    required = required_summaries(
        ((fid, row[1], row[2], row[8], row[7]) for fid, row in build.filings.items()),
        {
            fid: annual_sections(annual.filing.regulator, annual.filing.chunks)
            for fid, annual in build.annual.items()
        },
    )
    relaxed = build.options.allow_unapproved or build.options.preview
    if stale and not relaxed:
        build.problems.append(
            f"release build refused: {len(stale)} approved summaries do not match the current "
            f"source text, prompt version, model or word lists ({', '.join(stale)})"
        )
    if unbound and not build.options.allow_unapproved:
        build.problems.append(
            f"build refused: {len(unbound)} approved summaries do not match the lines "
            f"their approved_sha256 was recorded for ({', '.join(unbound)})"
        )
    missing = sorted(
        fid
        for fid, pairs in required.items()
        if any((fid, lang, section) not in approved
               for lang, section in pairs if (fid, section) not in left_out)
    )
    if missing and not relaxed:
        shown = ", ".join(missing[:10]) + (" ..." if len(missing) > 10 else "")
        build.problems.append(
            f"release build refused: {len(missing)} exported filings lack approved summaries "
            f"({shown}); use --allow-unapproved for a development build"
        )
    build.report["summaries"] = {
        "approved_rows": len(rows),
        "not_approved_rows_skipped": not_approved,
        "stale_approved_rows_skipped": stale,
        "unbound_approved_rows_skipped": unbound,
        "filings_needing_summaries": len(required),
        "filings_without_approved_summaries": missing,
    }
    return rows


def _owner_excluded_sections(build: _Build) -> set[tuple[str, str]]:
    """The annual-report sections the owner excluded (D114), as ``(filing id, section)``.

    Such a section ships no summary in any mode and a release does not wait for one; the filing
    and its figures still ship. An id that is not an annual filing in the build input refuses
    the build, so a typo cannot pass for an exclusion and an event filing is never named here."""
    annual = {_filing_id(f.regulator, f.filing_key) for f in build.data.annual_filings}
    entries = sorted(build.data.excluded_sections, key=lambda e: (e.filing_id, e.section))
    build.problems.extend(
        f"{e.filing_id}: {e.section} listed as an owner-excluded section but not an annual "
        "filing in the build input"
        for e in entries if e.filing_id not in annual
    )  # fmt: skip
    build.report["owner_excluded_sections"] = {
        "count": len(entries),
        "sections": [
            {"id": e.filing_id, "section": e.section, "decided_on": e.decided_on.isoformat(),
             "reason": e.reason, "in_scope": e.filing_id in build.filings}
            for e in entries
        ],
    }  # fmt: skip
    return {(e.filing_id, e.section) for e in entries}


def _summary_sources(
    build: _Build, rows: list[tuple], approved: set[tuple[str, str, str]]
) -> list[tuple]:
    """Fill ``build.sources`` for the summary rows that ship and return those rows (D101).

    A release refuses a line without a current record, and an unsupported or unsourced line the
    owner did not accept. A development build or a preview leaves such a section out in both
    languages; a line without a record ships there without a source sentence."""
    index = build.faithfulness
    release = not (build.options.allow_unapproved or build.options.preview)
    if release and index.missing is not None:
        build.problems.append(
            f"release build refused: no faithfulness report at {index.missing}; run "
            "make faithfulness AS_OF=<the summary run's --as-of>"
        )
    sources: dict[tuple[str, str, str], list[tuple]] = {}
    withheld: set[tuple[str, str]] = set()
    unchecked: list[str] = []
    accepted = 0
    for row in rows:
        filing_id, lang, section = row[:3]
        excerpt_lang = faithfulness.SOURCE_LANG[filing_id.split(":")[0].upper()]
        found: list[tuple] = []
        for number, line in enumerate((r for r in row[3:6] if r is not None), start=1):
            key = (filing_id, lang, section, number)
            where = f"{filing_id} {lang}/{section} line {number}"
            if index.accepted(key, line, row[7]):
                accepted += 1
                continue
            record = index.current(key, line, row[7])
            if record is None:
                unchecked.append(where)
                continue
            line_rows = faithfulness.source_rows(key, record, excerpt_lang)
            if not line_rows:
                withheld.add((filing_id, section))
                if release:
                    build.problems.append(
                        f"release build refused: {where} is {record['verdict']} with no source "
                        "sentence; unsupported lines never ship unless the owner accepts them"
                    )
            found += line_rows
        sources[(filing_id, lang, section)] = found
    if release and index.missing is None and unchecked:
        shown = ", ".join(unchecked[:10]) + (" ..." if len(unchecked) > 10 else "")
        build.problems.append(
            f"release build refused: {len(unchecked)} summary lines have no faithfulness record "
            f"from {faithfulness.ALIGNER_VERSION} for their text and approval; rerun make "
            f"faithfulness ({shown})"
        )
    kept = []
    for row in rows:
        if (row[0], row[2]) in withheld:
            approved.discard(row[:3])
            continue
        kept.append(row)
        build.sources += sources[row[:3]]
    build.report["summary_sources"] = {
        "aligner_version": faithfulness.ALIGNER_VERSION,
        "rows": len(build.sources),
        "lines_accepted_without_source": accepted,
        "lines_without_record": unchecked,
        "sections_withheld": sorted(f"{fid} {section}" for fid, section in withheld),
    }
    return kept
