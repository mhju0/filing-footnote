"""Select event filings and notices and replay their structured facts."""

from __future__ import annotations

import datetime
import functools
import hashlib
import json
import re
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from typing import Any

from app.build.export_state import _Build, _company_id, _filing_id
from app.build.model import (
    DECIMAL_VALUE_KINDS,
    FACT_VALUE_KINDS,
    BuildInput,
    CompanyRow,
    EventRow,
    canonical_decimal,
    event_source_text,
)
from app.build.verify import (
    VerifyError,
    check_fact,
    link_problems,
)
from app.clients.dart_events import load_facts_contract
from app.filings.categories import load_contract as load_categories_contract
from app.ingest.events import _superseded_by_rm, window_bounds


def _event_source_sha256(event: EventRow) -> str:
    """The SHA-256 of the stored body text and the facts when a body is stored (SEC 8-K text).

    A DART row stores no body, so its hash is a placeholder over the regulator's list row and
    the fact fields.
    """
    facts = sorted([f.key, f.source_field, f.raw] for f in event.facts)
    if event.body_text is not None:
        payload: dict[str, Any] = {"body_text": event.body_text, "facts": facts}
    else:
        payload = {
            "regulator": event.regulator,
            "filing_key": event.filing_key,
            "company_key": event.company_key,
            "report_nm": event.report_nm,
            "filed_on": event.filed_on.isoformat() if event.filed_on else None,
            "rm": event.rm,
            "sec_items": event.sec_items,
            "facts": facts,
        }
    text = json.dumps(payload, sort_keys=True, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def _shown_versions(events: list[EventRow], as_of: datetime.date) -> tuple[set[str], set[str]]:
    """Filing keys of the version each correction chain shows as of ``as_of``, and the keys
    of filings marked 정 that are hidden because no correction of theirs can be resolved.

    Chains are the ingest's (see :func:`app.build.source.event_rows`). The shown version is
    the newest chain member filed on or before ``as_of``. DART's rm 정 marks a filing a later
    correction replaced. Such a filing is shown only when a correction of it can be resolved
    and that correction was filed after ``as_of``. A correction of it has the same target
    (company, base report name, subsidiary flag and first filing date): one linked into its
    chain, or an orphan whose stated first filing date is the filing's. A same-name correction
    of a different filing never counts. With no such correction in the data, at any date, the
    filing is hidden as unresolved, as ingest's ``is_latest`` hides it.
    """
    listed = [e for e in events if e.filed_on is not None and e.excluded_reason is None]
    chains: dict[str, list[EventRow]] = defaultdict(list)
    for event in listed:
        if event.filed_on <= as_of:
            chains[event.chain_key].append(event)
    shown, unresolved = set(), set()
    for members in chains.values():
        newest = max(members, key=lambda e: (e.filed_on, e.filing_key))
        if _superseded_by_rm(newest.rm):
            replacing = [
                other
                for other in listed
                if other.is_correction
                and newest.target_key is not None
                and other.target_key == newest.target_key
                and (other.filed_on, other.filing_key) > (newest.filed_on, newest.filing_key)
            ]
            if not replacing:
                unresolved.add(newest.filing_key)
                continue
            if any(other.filed_on <= as_of for other in replacing):
                continue
        shown.add(newest.filing_key)
    return shown, unresolved


def notice_categories() -> frozenset[str]:
    """Category keys exported as notices, not as summarised events (D76)."""
    return frozenset(c["key"] for c in load_categories_contract()["notice_categories"])


@dataclass
class EventScope:
    """The event filings a build exports, and why every other one is not."""

    exported: list[EventRow]  # in (regulator, filing_key) order
    window: tuple[datetime.date, datetime.date]
    notices: list[EventRow] = field(default_factory=list)  # in (regulator, filing_key) order
    undated: list[str] = field(default_factory=list)
    outside_window: int = 0
    excluded: list[dict[str, str]] = field(default_factory=list)
    superseded: list[str] = field(default_factory=list)
    superseded_unresolved: list[str] = field(default_factory=list)
    without_body: list[str] = field(default_factory=list)
    capped: dict[str, list[str]] = field(default_factory=dict)  # company id -> dropped ids


def event_scope(data: BuildInput, as_of: datetime.date, *, event_cap: int) -> EventScope:
    """The one rule for which events a build exports and summarises (D72, D76).

    Filed inside the 12-month window, not excluded, the shown version of its correction chain
    (:func:`_shown_versions`), with a stored body text (an event without one can never get a
    summary and does not count toward the cap), and at most :data:`event_cap` per company:
    the newest by ``filed_on``, ties broken by ``filing_key`` descending. A filing in a notice
    category that passes the window and version rules goes to ``notices`` instead: it needs no
    body, is never capped and never summarised.
    """
    start, end = window_bounds(as_of)
    scope = EventScope([], (start, end))
    events = sorted(data.events, key=lambda e: (e.regulator, e.filing_key))
    shown, unresolved = _shown_versions(events, as_of)
    notices = notice_categories()
    per_company: dict[tuple[str, str], list[EventRow]] = defaultdict(list)
    for event in events:
        fid = _filing_id(event.regulator, event.filing_key)
        if event.filed_on is None:
            scope.undated.append(fid)
            continue
        if not start <= event.filed_on <= end:
            scope.outside_window += 1
            continue
        if event.excluded_reason is not None:
            scope.excluded.append({"id": fid, "reason": event.excluded_reason})
            continue
        if event.filing_key in unresolved:
            scope.superseded_unresolved.append(fid)
            continue
        if event.filing_key not in shown:
            scope.superseded.append(fid)
            continue
        if event.category in notices:
            scope.notices.append(event)
            continue
        if event_source_text(event) is None:
            scope.without_body.append(fid)
            continue
        per_company[(event.regulator, event.company_key)].append(event)
    kept: set[tuple[str, str]] = set()
    for (regulator, company_key), members in per_company.items():
        newest = sorted(members, key=lambda e: (e.filed_on, e.filing_key), reverse=True)
        kept.update((e.regulator, e.filing_key) for e in newest[:event_cap])
        if len(newest) > event_cap:
            scope.capped[_company_id(regulator, company_key)] = [
                _filing_id(e.regulator, e.filing_key) for e in newest[event_cap:]
            ]
    scope.exported = [e for e in events if (e.regulator, e.filing_key) in kept]
    return scope


def _event_filings(
    build: _Build, companies: dict[tuple[str, str], CompanyRow], *, event_cap: int
) -> None:
    categories_contract = load_categories_contract()
    categories = {c["key"] for c in categories_contract["categories"]}
    reasons = set(categories_contract["excluded_reasons"])
    prefix_re = re.compile(categories_contract["dart"]["correction_prefix_pattern"])

    def form(event: EventRow) -> str:
        if event.regulator == "SEC":
            return event.report_nm  # 8-K or 8-K/A
        return " ".join(prefix_re.sub("", event.report_nm).split())

    scope = event_scope(build.data, build.options.as_of, event_cap=event_cap)
    _owner_excluded(build, scope)
    build.problems.extend(f"{fid}: no filing date" for fid in scope.undated)
    for item in scope.excluded:
        if item["reason"] not in reasons:
            build.problems.append(f"{item['id']}: unknown excluded reason {item['reason']!r}")

    fact_errors: list[dict[str, str]] = []
    fact_checks: list[dict[str, str]] = []
    for event in scope.exported:
        fid = _filing_id(event.regulator, event.filing_key)
        if event.category not in categories:
            build.problems.append(f"{fid}: unknown category {event.category!r}")
            continue
        if (event.regulator, event.company_key) not in companies:
            build.problems.append(f"{fid}: no company row for {event.company_key}")
            continue
        build.problems.extend(f"{fid}: {p}" for p in link_problems(event.url))
        company_id = _company_id(event.regulator, event.company_key)
        build.filings[fid] = (
            fid, company_id, "event", event.category, form(event),
            event.sec_items, event.report_nm, event.filed_on.isoformat(), None, event.url or "",
            int(event.is_correction), _event_source_sha256(event),
        )  # fmt: skip
        build.filing_kinds[fid] = "event"
        build.filing_company[fid] = company_id
        build.events[fid] = event
        _event_facts(build, fid, company_id, event, fact_errors, fact_checks)

    for event in scope.notices:
        fid = _filing_id(event.regulator, event.filing_key)
        if (event.regulator, event.company_key) not in companies:
            build.problems.append(f"{fid}: no company row for {event.company_key}")
            continue
        build.problems.extend(f"{fid}: {p}" for p in link_problems(event.url))
        company_id = _company_id(event.regulator, event.company_key)
        build.notices[fid] = (
            fid, company_id, event.category, event.report_nm, event.filed_on.isoformat(),
            event.url or "", int(event.is_correction),
        )  # fmt: skip
        build.notice_company[fid] = company_id

    by_reason = Counter(e["reason"] for e in scope.excluded)
    build.report["excluded_filings"] = {
        "count": len(scope.excluded),
        "by_reason": dict(sorted(by_reason.items())),
        "filings": scope.excluded,
    }
    build.report["superseded_filings"] = {
        "count": len(scope.superseded),
        "ids": scope.superseded,
    }
    build.report["superseded_unresolved"] = {
        "count": len(scope.superseded_unresolved),
        "ids": scope.superseded_unresolved,
    }
    build.report["event_filings_outside_window"] = {
        "window": [scope.window[0].isoformat(), scope.window[1].isoformat()],
        "count": scope.outside_window,
    }
    build.report["event_filings_without_body"] = {
        "count": len(scope.without_body),
        "ids": scope.without_body,
    }
    build.report["event_filings_over_cap"] = {
        "cap": event_cap,
        "count": sum(len(ids) for ids in scope.capped.values()),
        "by_company": {cid: len(ids) for cid, ids in sorted(scope.capped.items())},
        "ids": sorted(i for ids in scope.capped.values() for i in ids),
    }
    build.report["notices"] = {
        "count": len(build.notices),
        "by_company": dict(sorted(Counter(build.notice_company.values()).items())),
        "by_category": dict(sorted(Counter(row[2] for row in build.notices.values()).items())),
    }
    build.report["fact_errors"] = {"count": len(fact_errors), "facts": fact_errors}
    build.report["fact_checks"] = fact_checks


def _owner_excluded(build: _Build, scope: EventScope) -> None:
    """Leave out the event filings the owner excluded (D109), in every mode, and say why.

    Applied after :func:`event_scope`, cap included, so leaving one out never brings another
    filing into the bundle. An id that is not an event filing in the build input refuses the
    build, so a typo cannot pass for an exclusion."""
    events = {_filing_id(e.regulator, e.filing_key) for e in build.data.events}
    excluded = {e.filing_id: e for e in build.data.excluded}
    build.problems.extend(
        f"{fid}: listed as owner-excluded but not an event filing in the build input"
        for fid in sorted(set(excluded) - events)
    )
    shown = {_filing_id(e.regulator, e.filing_key) for e in (*scope.exported, *scope.notices)}
    scope.exported = [e for e in scope.exported
                      if _filing_id(e.regulator, e.filing_key) not in excluded]  # fmt: skip
    scope.notices = [e for e in scope.notices
                     if _filing_id(e.regulator, e.filing_key) not in excluded]  # fmt: skip
    build.report["owner_excluded_filings"] = {
        "count": len(excluded),
        "filings": [
            {"id": fid, "decided_on": e.decided_on.isoformat(), "reason": e.reason,
             "in_scope": fid in shown}
            for fid, e in sorted(excluded.items())
        ],
    }  # fmt: skip


@functools.cache
def _facts_index() -> dict[tuple[str, str, str], tuple[str, int]]:
    """(regulator, fact key, source field) -> (origin, order in the contract).

    A DART origin is ``opendart:<endpoint>.<field>``, or ``dartdoc:<table>.<key>`` for a fact
    read from a filing's table; a SEC origin is the contract's ``sec:submissions.<field>`` as
    it stands.
    """
    contract = load_facts_contract()
    index = {}
    for spec in contract["endpoints"]:
        for order, item in enumerate(spec["fields"]):
            origin = f"opendart:{spec['endpoint']}.{item['source_field']}"
            index[("DART", item["key"], item["source_field"])] = (origin, order)
    for spec in contract["documents"]:
        for order, item in enumerate(spec["fields"]):
            origin = f"dartdoc:{spec['table']}.{item['key']}"
            index[("DART", item["key"], item["source_field"])] = (origin, order)
    for order, item in enumerate(contract["sec"]["fields"]):
        index[("SEC", item["key"], item["source_field"])] = (item["source_field"], order)
    return index


def _event_facts(
    build: _Build,
    fid: str,
    company_id: str,
    event: EventRow,
    fact_errors: list[dict[str, str]],
    fact_checks: list[dict[str, str]],
) -> None:
    index = _facts_index()
    usable = []
    for fact in event.facts:
        if fact.error is not None:
            fact_errors.append({"filing_id": fid, "fact_key": fact.key, "error": fact.error})
            continue
        located = index.get((event.regulator, fact.key, fact.source_field))
        if located is None:
            build.problems.append(f"{fid}: fact {fact.key}/{fact.source_field} not in contract")
            continue
        usable.append((located[1], located[0], fact))
    for position, (_, origin, fact) in enumerate(sorted(usable, key=lambda u: u[0]), start=1):
        value_kind = FACT_VALUE_KINDS.get(fact.kind)
        if value_kind is None:
            build.problems.append(f"{fid}: fact {fact.key} has unknown kind {fact.kind!r}")
            continue
        if value_kind in DECIMAL_VALUE_KINDS and fact.value_decimal is not None:
            value_text = canonical_decimal(fact.value_decimal)
        elif value_kind == "date" and fact.value_date is not None:
            value_text = fact.value_date.isoformat()
        elif value_kind == "text" and fact.value_text is not None:
            value_text = fact.value_text
        else:
            build.problems.append(f"{fid}: fact {fact.key} has no {fact.kind} value")
            continue
        try:
            pinned = check_fact(
                build.pinned,
                filing_id=fid,
                company_id=company_id,
                stock_code=event.stock_code,
                origin=origin,
                fact_key=fact.key,
                value_text=value_text,
            )
        except VerifyError as exc:
            build.problems.append(f"{fid}: fact {fact.key}: {exc}")
            continue
        build.facts.append((fid, position, fact.key, value_kind, value_text, fact.unit, origin))
        fact_checks.append(
            {"filing_id": fid, "fact_key": fact.key, "pinned": pinned, "result": "match"}
        )
