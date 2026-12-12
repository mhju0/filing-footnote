"""Export the build database to the bundled SQLite file (build plan section 4, ADR 0006).

    python -m app.build.export --as-of 2026-11-17 --out dist/footnote.sqlite \\
        --pinned data/pinned [--allow-unapproved | --preview]

The build either writes a file whose every figure and fact matched a pinned regulator
response, or exits 1 and leaves no bundle and no report at the output paths. Both files are
written in a fresh temporary directory and moved into place only after both are complete.
A failed build removes outputs an earlier build left at the same paths rather than keep them,
so a file at ``--out`` is always the result of the latest successful run. Next to the file it
writes ``<name>.report.json`` (``footnote.sqlite`` -> ``footnote.report.json``): row counts,
per-figure checks, excluded filings, file SHA-256 and size.

Release is the default: it refuses when a filing that needs summaries lacks approved ones
in both languages and every section (:data:`app.build.model.ANNUAL_SCOPE`), when a summary
line fails the neutrality guard, and when ``--prompt-version`` is ``none``.
``--allow-unapproved`` is for development builds only and is recorded in
``build_meta.allow_unapproved``; ``python -m app.build.verify --release`` refuses such a file.
Summaries not yet approved are never written, because ``review_state`` must be ``approved``.
Nor is an approved row whose lines do not give its ``approved_sha256``
(:func:`app.build.model.approval_sha256`, D118): the lines are not the ones the owner approved.
A release and a preview refuse such a row; a development build leaves it out and lists it.
Glossary entries (``contracts/glossary.json``, D81) follow the same split: a release build
refuses while any entry is unapproved and every build runs the neutrality guard on them; a
development build writes the unapproved entries too, since ``allow_unapproved`` marks the file.

``--preview`` (D90) is for internal TestFlight builds made before every summary is approved. It
relaxes only two release refusals: a filing without approved summaries and a stale approved row
are left out and listed in the report. Everything else stays on: the neutrality guard,
``prompt_version`` ``none``, ``restatement_unchecked`` and the figure checks. Unapproved glossary
entries are omitted, never written, and do not refuse the build. A preview records
``allow_unapproved = 0`` and ``preview = 1`` in ``build_meta``; ``python -m app.build.verify
--release`` refuses it. Only approved summaries are ever written, in every mode.

Source sentences (D101): every exported summary line gets its rows in ``summary_sources``,
copied from the faithfulness report (``--faithfulness``, default
``data/summaries/faithfulness.jsonl``, D97) when its record is from the current aligner for
exactly that line and approval. A supported or partly line ships its span sentences, a template
line one row without an excerpt, and a line the owner accepted
(``data/summaries/faithfulness_accepted.jsonl``) no row. A release refuses a line without a
current record and an unsupported or unsourced line the owner has not accepted. A development
build or a preview leaves such a section out in both languages and lists it in the report, and
ships a line without a record without a source sentence.

Event filings: the version of each correction chain shown is the newest one filed on or
before ``--as-of``; ingest's ``is_latest`` is not used. At most ten events per company are
exported, the newest, and an event without a stored body text is left out
(:func:`event_scope`). Notice filings (D76) go to the ``notices`` table: same window and
correction rule, no body needed, no cap, never summarised. Annual filings follow
:data:`app.build.model.ANNUAL_SCOPE`. The event filings the owner excluded
(``data/summaries/excluded_filings.jsonl``, ``--excluded``, D109) are left out in every mode,
after the cap, and listed with their reason and date in the report and the output. An entry
that names no event filing in the build input refuses the build. The annual-report sections the
owner excluded (``data/summaries/excluded_sections.jsonl``, ``--excluded-sections``, D114) ship
no summary and a release does not wait for one; the filing and its figures still ship. An entry
that names no annual filing in the build input refuses the build.

Figures cover two fiscal years per company: the year of its latest annual filing and the
year before (D79). The newest filing that states a figure is its source; a figure whose
value an earlier filing stated differently under the same regulator tag is restated, and
both values are read from their pinned responses. The report lists restated figures,
``tag_changed``, ``restatement_unchecked`` (a release build refuses these), ``mixed_basis``
figures left out so one year has one basis, and each company and metric without both years
(``figure_gaps``).

Output depends only on the database contents and the arguments: ``--as-of`` replaces the
clock, ``--source-revision`` (default ``git rev-parse HEAD``) names the pipeline, rows are
inserted in primary-key order and every collection is sorted before use. The default revision
ends in ``-dirty`` when a tracked file differs from HEAD, and a release build refuses such a
revision: a release bundle names a commit that holds everything it was built from.
"""

from __future__ import annotations

import argparse
import asyncio
import datetime
import json
import os as os
import subprocess
import sys
from collections.abc import Callable, Sequence
from pathlib import Path

from app.build import faithfulness
from app.build.bundle import (
    SCHEMA_VERSION,
    TABLES,
)
from app.build.export_events import EventScope as EventScope
from app.build.export_events import _event_filings
from app.build.export_events import event_scope as _event_scope
from app.build.export_events import notice_categories as notice_categories
from app.build.export_periodic import ANNUAL_CATEGORY as ANNUAL_CATEGORY
from app.build.export_periodic import QUARTER_METRICS as QUARTER_METRICS
from app.build.export_periodic import _annual_filings, _annual_versions, _figures, _quarters
from app.build.export_periodic import annual_summary_filings as annual_summary_filings
from app.build.export_sqlite import remove_outputs, report_path_for, validate_outputs, write_bundle
from app.build.export_state import BACKEND_DIR, CURRENCY, BuildOptions, Bundle, _Build
from app.build.export_state import (
    DEFAULT_EVENT_PROMPT_VERSION as DEFAULT_EVENT_PROMPT_VERSION,
)
from app.build.export_state import (
    DEFAULT_LLM_MODEL as DEFAULT_LLM_MODEL,
)
from app.build.export_state import (
    DEFAULT_PROMPT_VERSION as DEFAULT_PROMPT_VERSION,
)
from app.build.export_state import (
    _company_id as _company_id,
)
from app.build.export_state import (
    _filing_id as _filing_id,
)
from app.build.export_summaries import _summaries
from app.build.export_summaries import current_input_sha256 as current_input_sha256
from app.build.export_summaries import guard_source as guard_source
from app.build.glossary import glossary_problems, glossary_rows, load_glossary, release_problems
from app.build.model import SUMMARY_SECTIONS as SUMMARY_SECTIONS
from app.build.model import (
    BuildError,
    BuildInput,
    CompanyRow,
    is_reviewed_event_edition,
)
from app.build.verify import (
    DEFAULT_PINNED_DIR,
    NO_PROMPT_VERSION,
    PinnedResponses,
)

FAMILY_GLOSSARY_PATH = BACKEND_DIR.parent / "contracts" / "family-glossary.json"

REGULATOR_ORDER = {"DART": 0, "SEC": 1}
EVENT_CAP = 10  # the latest events kept per company (D72; ten since D76)


def build_bundle(
    data: BuildInput,
    options: BuildOptions,
    pinned_dirs: Sequence[Path],
    sources: faithfulness.RecordIndex | None = None,
) -> Bundle:
    """Select, convert and verify every row; raise :class:`BuildError` on any problem.
    ``sources`` holds the faithfulness records the summary lines' source sentences come from;
    none means no line has one, which only a development build or a preview accepts."""
    if is_reviewed_event_edition(options.llm_model, options.event_prompt_version):
        raise BuildError(["reviewed event editions use per-pair receipts and cannot be set "
                          "as the export's model and event prompt"])
    build = _Build(data, options, PinnedResponses(pinned_dirs))
    if sources is not None:
        build.faithfulness = sources
    companies = {(c.regulator, c.key): c for c in data.companies}
    _annual_versions(build, companies)
    _event_filings(build, companies, event_cap=EVENT_CAP)
    _figures(build)
    _annual_filings(build)
    _quarters(build, companies)
    company_rows = _companies(build, companies)
    summary_rows = _summaries(build, company_rows)
    if not options.allow_unapproved and options.prompt_version == NO_PROMPT_VERSION:
        build.problems.append(f"release build refused: --prompt-version is {NO_PROMPT_VERSION!r}")
    if not options.allow_unapproved and options.event_prompt_version == NO_PROMPT_VERSION:
        build.problems.append(
            f"release build refused: --event-prompt-version is {NO_PROMPT_VERSION!r}"
        )
    glossary = load_glossary()
    build.problems.extend(glossary_problems(glossary))
    if not options.allow_unapproved and not options.preview:
        build.problems.extend(release_problems(glossary))
    if build.problems:
        raise BuildError(build.problems)

    rows = {
        "companies": company_rows,
        "filings": list(build.filings.values()),
        "notices": list(build.notices.values()),
        "filing_summaries": summary_rows,
        "summary_sources": build.sources,
        "filing_facts": build.facts,
        "figures": build.figures,
        "quarter_figures": build.quarter_figures,
        "glossary": glossary_rows(glossary, allow_unapproved=options.allow_unapproved),
    }
    # Insert order is primary-key order; the loops above build rows in other orders.
    for table, table_rows in rows.items():
        columns, key = TABLES[table]
        index = [columns.index(k) for k in key]
        table_rows.sort(key=lambda r, index=index: tuple(r[i] for i in index))
    meta = {
        "schema_version": SCHEMA_VERSION,
        "data_as_of": options.as_of.isoformat(),
        "source_revision": options.source_revision,
        "llm_model": options.llm_model,
        "prompt_version": options.prompt_version,
        "allow_unapproved": int(options.allow_unapproved),
        "preview": int(options.preview),
        "aligner_version": faithfulness.ALIGNER_VERSION,
    }
    build.report["row_counts"] = {table: len(rows[table]) for table in sorted(rows)}
    return Bundle(rows, meta, build.report)


def event_scope(data: BuildInput, as_of: datetime.date) -> EventScope:
    """Apply the release event cap to the shared filing scope."""
    return _event_scope(data, as_of, event_cap=EVENT_CAP)


def _korean_names() -> dict[str, str]:
    glossary = json.loads(FAMILY_GLOSSARY_PATH.read_text(encoding="utf-8"))
    return {ticker: names[0] for ticker, names in glossary["companies"].items()}


def _companies(build: _Build, companies: dict[tuple[str, str], CompanyRow]) -> list[tuple]:
    used = set(build.filing_company.values()) | set(build.notice_company.values())
    year_end: dict[str, str] = {}
    for figure in sorted(build.figures, key=lambda f: f[6]):
        year_end[figure[1]] = figure[6][5:]  # MM-DD of the latest period end
    korean = _korean_names()
    selected = [c for c in companies.values() if _company_id(c.regulator, c.key) in used]
    selected.sort(key=lambda c: (REGULATOR_ORDER[c.regulator], c.ticker or "", c.key))
    rows = []
    for order, company in enumerate(selected, start=1):
        cid = _company_id(company.regulator, company.key)
        if not company.ticker:
            build.problems.append(f"{cid}: no ticker")
        if cid not in year_end:
            build.problems.append(f"{cid}: no annual figure states its fiscal year end")
        if company.regulator == "DART":
            name_ko, name_en = company.name, company.name_en
        else:
            name_en = company.name_en or company.name
            name_ko = korean.get(company.ticker or "", name_en)
        if not name_en:
            build.problems.append(f"{cid}: no English name")
        rows.append(
            (cid, company.regulator, company.ticker or "", name_ko, name_en or "",
             company.market, CURRENCY[company.regulator], year_end.get(cid, ""), order)
        )  # fmt: skip
    return rows


# -- command line --------------------------------------------------------------------------------


DIRTY_SUFFIX = "-dirty"


def _git_revision(cwd: Path = BACKEND_DIR) -> str:
    """``git rev-parse HEAD``, plus ``-dirty`` when a tracked file differs from HEAD (staged or
    not). Untracked files do not count."""
    head = subprocess.run(
        ["git", "rev-parse", "HEAD"], cwd=cwd, capture_output=True, text=True, check=True
    ).stdout.strip()
    status = subprocess.run(
        ["git", "status", "--porcelain", "--untracked-files=no"],
        cwd=cwd, capture_output=True, text=True, check=True,
    ).stdout  # fmt: skip
    return head + DIRTY_SUFFIX if status.strip() else head


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="python -m app.build.export",
        description="Export the bundled SQLite file and verify every figure in it.",
    )
    parser.add_argument("--as-of", required=True, type=datetime.date.fromisoformat)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--report", type=Path, help="default: <out stem>.report.json")
    parser.add_argument("--database-url", help="default: DATABASE_URL from the settings")
    parser.add_argument(
        "--pinned",
        type=Path,
        action="append",
        help=f"directory of pinned regulator responses, repeatable (default {DEFAULT_PINNED_DIR})",
    )
    parser.add_argument(
        "--source-revision",
        help="default: git rev-parse HEAD, with -dirty when tracked files have changes; a "
        "release refuses a -dirty revision",
    )
    parser.add_argument(
        "--approved",
        type=Path,
        help="file of approved summaries (default backend/data/summaries/approved.jsonl)",
    )
    parser.add_argument(
        "--excluded",
        type=Path,
        help="the owner's excluded filings (default backend/data/summaries/excluded_filings.jsonl, "
        "D109)",
    )
    parser.add_argument(
        "--excluded-sections",
        type=Path,
        help="the owner's excluded annual-report sections (default "
        "backend/data/summaries/excluded_sections.jsonl, D114)",
    )
    parser.add_argument(
        "--faithfulness",
        type=Path,
        default=faithfulness.REPORT_PATH,
        help="faithfulness report the source sentences come from (default "
        "data/summaries/faithfulness.jsonl, D97, D101)",
    )
    parser.add_argument("--llm-model", default=DEFAULT_LLM_MODEL)
    parser.add_argument(
        "--prompt-version",
        default=DEFAULT_PROMPT_VERSION,
        help=f"the annual summaries' prompt version; a release refuses {NO_PROMPT_VERSION!r}",
    )
    parser.add_argument(
        "--event-prompt-version",
        default=DEFAULT_EVENT_PROMPT_VERSION,
        help=f"the event summaries' prompt version; a release refuses {NO_PROMPT_VERSION!r}",
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--allow-unapproved",
        action="store_true",
        help="development build: export filings without approved summaries",
    )
    mode.add_argument(
        "--preview",
        action="store_true",
        help="preview build: leave out filings without approved summaries, keep every other check",
    )
    mode.add_argument("--release", action="store_true", help="release build (the default)")
    return parser


def _load_from_database(args: argparse.Namespace) -> BuildInput:
    from app.build.source import load_build_input
    from app.config import get_settings

    return asyncio.run(
        load_build_input(
            args.database_url or get_settings().database_url, args.approved, args.excluded,
            args.excluded_sections, as_of=args.as_of,
        )
    )


def run(
    argv: Sequence[str] | None = None,
    load: Callable[[argparse.Namespace], BuildInput] = _load_from_database,
) -> int:
    from app.build import model, source, summaries

    args = _parser().parse_args(argv)
    report_path = args.report or report_path_for(args.out)
    try:
        validate_outputs(
            args.out, report_path,
            (*(path for path in (args.approved, args.excluded, args.excluded_sections) if path),
             args.faithfulness,
             faithfulness.ACCEPTED_PATH, model.REVIEWED_EVENT_RECEIPTS,
             summaries.APPROVED_PATH, source.EXCLUDED_PATH, source.EXCLUDED_SECTIONS_PATH,
             summaries.STAGED_PATH, summaries.CALLS_PATH, faithfulness.REPORT_PATH,
             *(BACKEND_DIR.parent / "contracts").glob("*.json")),
            tuple(args.pinned or [DEFAULT_PINNED_DIR]),
        )
    except (BuildError, OSError, RuntimeError) as exc:
        print(f"FAIL unsafe export paths: {exc}", file=sys.stderr)
        return 1
    try:
        try:
            revision = args.source_revision or _git_revision()
        except (OSError, subprocess.CalledProcessError) as exc:
            raise BuildError([f"cannot read the git revision: {exc}"]) from exc
        if revision.endswith(DIRTY_SUFFIX) and not (args.allow_unapproved or args.preview):
            raise BuildError([
                f"release build refused: source revision {revision}: tracked files differ "
                "from HEAD; commit them first"
            ])  # fmt: skip
        options = BuildOptions(
            as_of=args.as_of,
            source_revision=revision,
            allow_unapproved=args.allow_unapproved,
            preview=args.preview,
            llm_model=args.llm_model,
            prompt_version=args.prompt_version,
            event_prompt_version=args.event_prompt_version,
        )
        bundle = build_bundle(load(args), options, args.pinned or [DEFAULT_PINNED_DIR],
                              faithfulness.load_index(args.faithfulness))  # fmt: skip
        report = write_bundle(bundle, args.out, report_path)
    except BuildError as exc:
        remove_outputs(args.out, report_path)
        for problem in exc.problems:
            print(f"FAIL {problem}", file=sys.stderr)
        print(
            f"build failed: {len(exc.problems)} problem(s); no bundle or report left at the "
            "output paths",
            file=sys.stderr,
        )
        return 1
    except BaseException:
        remove_outputs(args.out, report_path)
        raise
    counts = " ".join(f"{t}={n}" for t, n in report["row_counts"].items())
    print(f"content_sha256={report['build_meta']['content_sha256']}")
    print(f"file={args.out} size_bytes={report['file']['size_bytes']}")
    print(f"rows: {counts}")
    print(
        f"excluded={report['excluded_filings']['count']} "
        f"superseded={report['superseded_filings']['count']} "
        f"superseded_unresolved={report['superseded_unresolved']['count']} "
        f"fact_errors={report['fact_errors']['count']} mode={report['mode']}"
    )
    for item in report["owner_excluded_filings"]["filings"]:
        state = "left out" if item["in_scope"] else "not in scope at --as-of"
        print(f"owner-excluded {item['id']} ({state}; decided {item['decided_on']}): "
              f"{item['reason']}")  # fmt: skip
    for item in report["owner_excluded_sections"]["sections"]:
        state = "summary left out" if item["in_scope"] else "not in scope at --as-of"
        print(f"owner-excluded {item['id']} {item['section']} ({state}; decided "
              f"{item['decided_on']}): {item['reason']}")  # fmt: skip
    print(f"report={report_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(run())
