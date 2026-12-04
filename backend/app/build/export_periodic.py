"""Choose and verify annual and quarterly filing figures."""

from __future__ import annotations

import datetime
import re
from collections import Counter, defaultdict
from typing import Any

from app.build.export_state import (
    BuildOptions,
    _Annual,
    _Build,
    _Candidate,
    _company_id,
    _filing_id,
)
from app.build.model import (
    AnnualFilingRow,
    BuildInput,
    CompanyRow,
    FinancialRow,
    canonical_decimal,
    latest_annual_ids,
)
from app.build.verify import (
    BASIS,
    FigureRef,
    PinnedResponses,
    QuarterRef,
    VerifyError,
    check_figure,
    check_quarter_figure,
    dart_fiscal_period,
    dart_quarter_period,
    link_problems,
)
from app.filings.categories import load_contract as load_categories_contract
from app.financials.vocabulary import ReportedMetric

# (regulator, stored filing_type) -> section-4 form for an annual report.
ANNUAL_FORMS: dict[tuple[str, str], str] = {
    ("DART", "business_report"): "사업보고서",
    ("SEC", "10-K"): "10-K",
}
ANNUAL_CATEGORY = "annual"
# (regulator, stored filing_type) -> form for a quarterly or half-year report (I11).
QUARTERLY_FORMS: dict[tuple[str, str], str] = {
    ("DART", "quarterly_report"): "분기보고서",
    ("DART", "half_year_report"): "반기보고서",
    ("SEC", "10-Q"): "10-Q",
}
QUARTERLY_CATEGORY = "quarterly"
# The quarter report's figures (I11, board 15): revenue, operating income, and net income
# attributable to owners where reported, else net income. The app picks between the last two.
QUARTER_METRICS = ("revenue", "operating_income", "net_income_attributable", "net_income")
# A filing's period label -> fiscal quarter: DART 'YYYY-Q1' / 'YYYY-H1' / 'YYYY-Q3', SEC
# 'YYYY-Q1' to 'YYYY-Q3'.
_QUARTER_PERIOD_RE = re.compile(r"([0-9]{4})-(Q1|H1|Q2|Q3)")
_QUARTER_OF = {"Q1": 1, "H1": 2, "Q2": 2, "Q3": 3}
_ANNUAL_PERIOD_RE = re.compile(r"([0-9]{4})-annual")
_REPORTED_METRICS = frozenset(m.value for m in ReportedMetric)


# -- annual filings (ANNUAL_SCOPE) ---------------------------------------------------------------


def _annual_versions(build: _Build, companies: dict[tuple[str, str], CompanyRow]) -> None:
    """Annual filings filed on or before --as-of, newest version per company and period."""
    prefix_re = re.compile(load_categories_contract()["dart"]["correction_prefix_pattern"])
    skipped: Counter[str] = Counter()
    versions: dict[tuple[str, int], list[tuple[AnnualFilingRow, str]]] = defaultdict(list)
    for filing in sorted(build.data.annual_filings, key=lambda f: (f.regulator, f.filing_key)):
        fid = _filing_id(filing.regulator, filing.filing_key)
        if (filing.regulator, filing.filing_type) not in ANNUAL_FORMS:
            if (filing.regulator, filing.filing_type) not in QUARTERLY_FORMS:
                skipped[f"filing_type:{filing.filing_type}"] += 1
            continue
        match = _ANNUAL_PERIOD_RE.fullmatch(filing.period or "")
        if match is None:
            build.problems.append(f"{fid}: annual period {filing.period!r} is not 'YYYY-annual'")
            continue
        if filing.filed_on is None:
            build.problems.append(f"{fid}: no filing date")
            continue
        if filing.filed_on > build.options.as_of:
            skipped["filed_after_as_of"] += 1
            continue
        if (filing.regulator, filing.company_key) not in companies:
            build.problems.append(f"{fid}: no company row for {filing.company_key}")
            continue
        company_id = _company_id(filing.regulator, filing.company_key)
        versions[(company_id, int(match.group(1)))].append((filing, fid))

    replaced = []
    for (company_id, year), members in sorted(versions.items()):
        filing, fid = max(members, key=lambda m: (m[0].filed_on, m[1]))
        replaced += sorted(other for _, other in members if other != fid)
        corrected = len(members) > 1 or bool(prefix_re.match(filing.title))
        build.annual[fid] = _Annual(filing, company_id, year, corrected)
    build.report["annual_filings_not_exported"] = dict(sorted(skipped.items()))
    build.report["annual_versions_replaced"] = {"count": len(replaced), "ids": replaced}


def _annual_filings(build: _Build) -> None:
    """Export the kept annual versions that are the source of an exported figure."""
    contract = load_categories_contract()
    if ANNUAL_CATEGORY not in {c["key"] for c in contract.get("non_event_categories", [])}:
        build.problems.append(f"category {ANNUAL_CATEGORY!r} is not in the categories contract")
    sources = {figure[2] for figure in build.figures}
    unused = []
    for fid, annual in sorted(build.annual.items()):
        if fid not in sources:
            unused.append(fid)
            continue
        filing = annual.filing
        build.problems.extend(f"{fid}: {p}" for p in link_problems(filing.url))
        build.filings[fid] = (
            fid, annual.company_id, "annual", ANNUAL_CATEGORY,
            ANNUAL_FORMS[(filing.regulator, filing.filing_type)], None, filing.title,
            filing.filed_on.isoformat(), f"FY{annual.year}", filing.url or "",
            int(annual.is_corrected), filing.source_text_sha256,
        )  # fmt: skip
        build.filing_kinds[fid] = "annual"
        build.filing_company[fid] = annual.company_id
    build.report["annual_filings_without_figures"] = {"count": len(unused), "ids": unused}


# -- quarterly filings (I11) ---------------------------------------------------------------------


def _quarters(build: _Build, companies: dict[tuple[str, str], CompanyRow]) -> None:
    """Each company's latest quarterly report filed on or before --as-of, with its
    three-month figures and the same three months a year earlier, each checked against the
    pinned response. Only a company that already has an exported event or annual filing gets
    one. A figure missing for either quarter is listed in the report's ``quarter_gaps``; a
    report with no figure for its own quarter is not exported and is listed in
    ``quarterly_filings_without_figures``."""
    contract = load_categories_contract()
    if QUARTERLY_CATEGORY not in {c["key"] for c in contract.get("non_event_categories", [])}:
        build.problems.append(f"category {QUARTERLY_CATEGORY!r} is not in the categories contract")
    prefix_re = re.compile(contract["dart"]["correction_prefix_pattern"])
    exported_companies = {build.filing_company[fid] for fid in build.filings}
    latest: dict[str, tuple[tuple, AnnualFilingRow, str, int, int]] = {}
    versions: Counter[tuple[str, int, int]] = Counter()
    for filing in sorted(build.data.annual_filings, key=lambda f: (f.regulator, f.filing_key)):
        if (filing.regulator, filing.filing_type) not in QUARTERLY_FORMS:
            continue
        fid = _filing_id(filing.regulator, filing.filing_key)
        match = _QUARTER_PERIOD_RE.fullmatch(filing.period or "")
        if match is None:
            build.problems.append(f"{fid}: quarterly period {filing.period!r} is not 'YYYY-Qn'")
            continue
        if filing.filed_on is None or filing.filed_on > build.options.as_of:
            continue
        company_id = _company_id(filing.regulator, filing.company_key)
        if company_id not in exported_companies:
            continue
        year, quarter = int(match.group(1)), _QUARTER_OF[match.group(2)]
        versions[(company_id, year, quarter)] += 1
        rank = (year, quarter, filing.filed_on, fid)
        if company_id not in latest or rank > latest[company_id][0]:
            latest[company_id] = (rank, filing, fid, year, quarter)

    rows = defaultdict(list)
    for row in build.data.financials:
        rows[_filing_id(row.regulator, row.filing_key)].append(row)
    gaps: list[str] = []
    checks = 0
    without_figures: list[str] = []
    for company_id, (_, filing, fid, year, quarter) in sorted(latest.items()):
        figures = []
        for metric in QUARTER_METRICS:
            for fiscal_year in (year, year - 1):
                label = f"{fiscal_year}-Q{quarter}"
                found = [r for r in rows[fid] if r.metric == metric and r.period == label]
                if not found:
                    gaps.append(f"{fid} {metric} {label}")
                    continue
                figure = _quarter_figure(build, filing, fid, company_id, quarter, year, found[0])
                if figure is not None:
                    figures.append(figure)
                    checks += 1
        if not any(f[4] == year for f in figures):
            without_figures.append(fid)
            continue
        build.problems.extend(f"{fid}: {p}" for p in link_problems(filing.url))
        corrected = versions[(company_id, year, quarter)] > 1 or bool(prefix_re.match(filing.title))
        build.filings[fid] = (
            fid, company_id, "quarterly", QUARTERLY_CATEGORY,
            QUARTERLY_FORMS[(filing.regulator, filing.filing_type)], None, filing.title,
            filing.filed_on.isoformat(), f"FY{year}-Q{quarter}", filing.url or "",
            int(corrected), filing.source_text_sha256,
        )  # fmt: skip
        build.filing_kinds[fid] = "quarterly"
        build.filing_company[fid] = company_id
        build.quarter_figures.extend(figures)
    build.report["quarter_checks"] = checks
    exported = sorted(fid for fid, kind in build.filing_kinds.items() if kind == "quarterly")
    build.report["quarter_gaps"] = {"count": len(gaps), "ids": sorted(gaps)}
    build.report["quarterly_filings_without_figures"] = {
        "count": len(without_figures), "ids": without_figures,
    }
    build.report["quarterly_filings"] = {"count": len(exported), "ids": exported}


def _quarter_figure(
    build: _Build,
    filing: AnnualFilingRow,
    fid: str,
    company_id: str,
    quarter: int,
    year: int,
    row: FinancialRow,
) -> tuple | None:
    label = f"{fid} {row.metric} {row.period}"
    if row.period_kind != "duration":
        build.problems.append(f"{label}: not a duration figure")
        return None
    if row.regulator == "DART":
        try:
            start, end = dart_quarter_period(filing.title, year, quarter, row.fiscal_year)
        except VerifyError as exc:
            build.problems.append(f"{label}: {exc}")
            return None
    else:
        if row.period_start is None or row.period_end is None:
            build.problems.append(f"{label}: SEC figure without its own period dates")
            return None
        start, end = row.period_start, row.period_end
    value = canonical_decimal(row.value)
    try:
        check = check_quarter_figure(
            build.pinned,
            QuarterRef(
                company_id=company_id, filing_id=fid, filing_title=filing.title,
                filing_year=year, fiscal_quarter=quarter, metric=row.metric,
                fiscal_year=row.fiscal_year, period_start=start.isoformat(),
                period_end=end.isoformat(), value=value,
            ),
        )  # fmt: skip
    except VerifyError as exc:
        build.problems.append(f"{label}: {exc}")
        return None
    return (
        f"{company_id}|{row.metric}|{end.isoformat()}|{BASIS}", company_id, fid, row.metric,
        row.fiscal_year, quarter, start.isoformat(), end.isoformat(), value, row.unit,
        row.currency, BASIS, check.regulator_tag,
    )  # fmt: skip


# -- figures -------------------------------------------------------------------------------------


def _figure_candidate(build: _Build, row: FinancialRow) -> _Candidate | None:
    fid = _filing_id(row.regulator, row.filing_key)
    annual = build.annual.get(fid)
    if annual is None:
        return None
    label = f"{fid} {row.metric} {row.period}"
    if row.metric not in _REPORTED_METRICS:
        build.problems.append(f"{label}: metric not in the financial vocabulary")
        return None
    match = _ANNUAL_PERIOD_RE.fullmatch(row.period)
    if match is None or row.period_kind != "duration" or int(match.group(1)) != row.fiscal_year:
        build.problems.append(f"{label}: not an annual duration figure")
        return None
    if row.fiscal_year not in (annual.year, annual.year - 1):
        build.problems.append(f"{label}: not the filing's year or the year before")
        return None
    if row.regulator == "DART":
        try:
            start, end = dart_fiscal_period(annual.filing.title, annual.year, row.fiscal_year)
        except VerifyError as exc:
            build.problems.append(f"{label}: {exc}")
            return None
    else:
        # A 10-K's own year or its prior-year comparative, each with its own period dates.
        if (
            row.period_start is None
            or row.period_end is None
            or row.period_end.year != row.fiscal_year
        ):
            build.problems.append(f"{label}: SEC figure without its own period dates")
            return None
        start, end = row.period_start, row.period_end
    return _Candidate(
        row=row,
        company_id=annual.company_id,
        filing_id=fid,
        filed_on=annual.filing.filed_on,
        period_start=start,
        period_end=end,
    )


def _latest_years(build: _Build) -> dict[str, int]:
    """Per company, the fiscal year of its latest kept annual filing."""
    latest: dict[str, int] = {}
    for annual in build.annual.values():
        latest[annual.company_id] = max(latest.get(annual.company_id, annual.year), annual.year)
    return latest


def _figure_choices(
    build: _Build,
) -> list[tuple[tuple[str, str, str], _Candidate, list[_Candidate], bool]]:
    """Per (company, metric, period end): the candidate that wins, the earlier candidates
    that stated a different value, and whether the year's own annual report states it
    (else a comparative's value has nothing to be checked against). No pinned response is
    read here.

    Two fiscal years per company (D79): the year of its latest annual filing and the year
    before. An older annual filing still counts: its own-year value is the original that a
    later comparative restates, and it is the source when the latest filing does not
    state that year."""
    latest = _latest_years(build)
    groups: dict[tuple[str, str, str], list[_Candidate]] = defaultdict(list)
    outside = 0
    for row in build.data.financials:
        candidate = _figure_candidate(build, row)
        if candidate is None:
            continue
        if row.fiscal_year < latest[candidate.company_id] - 1:
            outside += 1
            continue
        key = (candidate.company_id, row.metric, candidate.period_end.isoformat())
        groups[key].append(candidate)
    build.report["figures_older_than_two_years"] = outside
    choices = []
    for key, candidates in sorted(groups.items()):
        # The newest filing that states the figure wins (filed date, then filing id); an
        # earlier, different value makes it a restated figure.
        chosen = max(candidates, key=lambda c: (c.filed_on, c.filing_id))
        originals = sorted(
            (c for c in candidates if c.row.value != chosen.row.value),
            key=lambda c: (c.filed_on, c.filing_id),
        )
        own_report = any(build.annual[c.filing_id].year == c.row.fiscal_year for c in candidates)
        choices.append((key, chosen, originals, own_report))
    return choices


def annual_summary_filings(data: BuildInput, as_of: datetime.date) -> set[str]:
    """The annual filings that need summaries: each company's latest kept annual version
    that is the source of a figure, chosen by the exporter's own rules (ANNUAL_SCOPE).

    The pinned responses are not read. A figure that fails its pinned check fails a release
    build, so a release exports exactly these filings as figure sources."""
    build = _Build(data, BuildOptions(as_of, "summaries", allow_unapproved=True),
                   PinnedResponses([]))  # fmt: skip
    _annual_versions(build, {(c.regulator, c.key): c for c in data.companies})
    sources = {chosen.filing_id for _, chosen, _, _ in _figure_choices(build)}
    return latest_annual_ids(
        (fid, annual.company_id, f"FY{annual.year}", annual.filing.filed_on.isoformat())
        for fid, annual in build.annual.items()
        if fid in sources
    )


def _check_candidate(build: _Build, candidate: _Candidate):
    """Re-read one candidate's value from its own filing's pinned response."""
    annual = build.annual[candidate.filing_id]
    return check_figure(
        build.pinned,
        FigureRef(
            company_id=candidate.company_id,
            filing_id=candidate.filing_id,
            filing_title=annual.filing.title,
            filing_year=annual.year,
            metric=candidate.row.metric,
            fiscal_year=candidate.row.fiscal_year,
            period_start=candidate.period_start.isoformat(),
            period_end=candidate.period_end.isoformat(),
            value=canonical_decimal(candidate.row.value),
        ),
    )


def _combined_eps_original(build: _Build, chosen: _Candidate) -> dict[str, Any] | None:
    """For a DART diluted EPS comparative: the value the year's own report states as one
    basic-and-diluted EPS line, read from its pinned response (D79). It is used only to
    check the comparative; no figure is exported from it."""
    if chosen.row.regulator != "DART":
        return None
    own = [
        (fid, annual)
        for fid, annual in sorted(build.annual.items())
        if annual.company_id == chosen.company_id and annual.year == chosen.row.fiscal_year
    ]
    if not own:
        return None
    fid, annual = own[0]
    found = build.pinned.dart_combined_diluted_eps(
        corp_code=annual.filing.company_key, rcept_no=annual.filing.filing_key,
        bsns_year=annual.year,
    )  # fmt: skip
    if found is None:
        return None
    value, check = found
    return {"filing_id": fid, "value": canonical_decimal(value),
            "regulator_tag": check.regulator_tag, "pinned": check.pinned,
            "combined_basic_and_diluted": True}  # fmt: skip


def _report_list(entries: list[dict[str, Any]]) -> dict[str, Any]:
    return {"count": len(entries), "figures": entries}


def _figures(build: _Build) -> None:
    """Check every chosen figure and its earlier values against the pinned responses, then
    keep one basis per company and fiscal year (D79).

    An earlier value under the same regulator tag makes the figure restated; under another
    tag it is reported as ``tag_changed`` and the figure is not restated. A prior-year
    figure that the year's own report does not state is ``restatement_unchecked``, which
    fails a release build. When a company's year has a restated figure, that year's figures
    that come only from an earlier report are ``mixed_basis`` and are not exported."""
    restated: list[dict[str, Any]] = []
    tag_changed: list[dict[str, Any]] = []
    unchecked: list[dict[str, Any]] = []
    combined_checks: list[dict[str, Any]] = []
    kept: list[tuple[str, _Candidate, Any, bool]] = []
    for (company_id, metric, period_end), chosen, originals, own_report in _figure_choices(build):
        figure_id = f"{company_id}|{metric}|{period_end}|{BASIS}"
        value = canonical_decimal(chosen.row.value)
        try:
            check = _check_candidate(build, chosen)
            # An earlier value is read from its own pinned response too.
            original_checks = [(c, _check_candidate(build, c)) for c in originals]
        except VerifyError as exc:
            build.problems.append(f"{figure_id}: {exc}")
            continue
        entry = {"id": figure_id, "value": value, "filing_id": chosen.filing_id,
                 "regulator_tag": check.regulator_tag}  # fmt: skip
        same_tag, other_tag = [], []
        for c, oc in original_checks:
            (same_tag if oc.regulator_tag == check.regulator_tag else other_tag).append(
                {
                    "filing_id": c.filing_id,
                    "value": canonical_decimal(c.row.value),
                    "regulator_tag": oc.regulator_tag,
                    "pinned": oc.pinned,
                }  # fmt: skip
            )
        lookup_problem = None
        if not own_report and metric == ReportedMetric.eps_diluted.value:
            try:
                combined = _combined_eps_original(build, chosen)
            except VerifyError as exc:
                # Without a readable response the figure stays unchecked, with the reason.
                combined, lookup_problem = None, str(exc)
            if combined is not None:
                own_report = True
                combined_checks.append({**entry, "original": combined})
                if combined["value"] != value:
                    same_tag.append(combined)
        if same_tag:
            restated.append({**entry, "originals": same_tag})
        if other_tag:
            tag_changed.append({**entry, "originals": other_tag})
        if not own_report:
            unchecked.append({**entry, "fiscal_year": chosen.row.fiscal_year,
                              **({"combined_eps_lookup": lookup_problem}
                                 if lookup_problem else {})})  # fmt: skip
            if not build.options.allow_unapproved:
                build.problems.append(
                    f"{figure_id}: release build refused: no annual report for its own year "
                    "to check a restatement against (restatement_unchecked)"
                )
        kept.append((figure_id, chosen, check, bool(same_tag)))

    restating: dict[tuple[str, int], set[str]] = defaultdict(set)
    for _, chosen, _, is_restated in kept:
        if is_restated:
            restating[(chosen.company_id, chosen.row.fiscal_year)].add(chosen.filing_id)
    checks: list[dict[str, Any]] = []
    mixed: list[dict[str, Any]] = []
    excluded: set[tuple[str, str, int]] = set()
    for figure_id, chosen, check, is_restated in kept:
        row = chosen.row
        value = canonical_decimal(row.value)
        restaters = restating.get((chosen.company_id, row.fiscal_year), set())
        if restaters and chosen.filing_id not in restaters:
            excluded.add((chosen.company_id, row.metric, row.fiscal_year))
            mixed.append({"id": figure_id, "value": value, "filing_id": chosen.filing_id,
                          "fiscal_year": row.fiscal_year,
                          "restated_by": sorted(restaters)})  # fmt: skip
            continue
        build.figures.append(
            (figure_id, chosen.company_id, chosen.filing_id, row.metric, row.fiscal_year,
             chosen.period_start.isoformat(), chosen.period_end.isoformat(), value, row.unit,
             row.currency, BASIS, int(is_restated), check.regulator_tag)
        )  # fmt: skip
        checks.append(
            {
                "id": figure_id,
                "value": value,
                "regulator_tag": check.regulator_tag,
                "pinned": check.pinned,
                "is_restated": is_restated,
                "result": "match",
            }
        )
    build.report["figure_checks"] = checks
    build.report["restated_figures"] = _report_list(restated)
    build.report["tag_changed"] = _report_list(tag_changed)
    build.report["restatement_unchecked"] = _report_list(unchecked)
    build.report["combined_eps_checks"] = _report_list(combined_checks)
    build.report["mixed_basis"] = _report_list(mixed)
    build.report["figure_gaps"] = _figure_gaps(build, excluded)


def _figure_gaps(build: _Build, excluded: set[tuple[str, str, int]]) -> list[dict[str, Any]]:
    """Each company and reported metric without a figure for both of its two fiscal years.
    The reason is ``not_stated`` (the ingested filings do not state it) or ``mixed_basis``
    (stated only by an earlier report for a year with restated figures, so not exported)."""
    present: dict[tuple[str, str], set[int]] = defaultdict(set)
    for figure in build.figures:
        present[(figure[1], figure[3])].add(figure[4])
    gaps = []
    for company_id, year in sorted(_latest_years(build).items()):
        for metric in ReportedMetric:
            missing = [y for y in (year - 1, year) if y not in present[(company_id, metric.value)]]
            left_out = [y for y in missing if (company_id, metric.value, y) in excluded]
            for reason, years in (
                ("not_stated", [y for y in missing if y not in left_out]),
                ("mixed_basis", left_out),
            ):
                if years:
                    gaps.append({"company_id": company_id, "metric": metric.value,
                                 "missing_years": years, "reason": reason})  # fmt: skip
    return gaps
