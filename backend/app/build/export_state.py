"""Types, identifiers and defaults shared by the SQLite export steps."""

from __future__ import annotations

import datetime
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from app.build import faithfulness
from app.build.model import (
    EVENT_PROMPT_VERSION,
    PROMPT_VERSION,
    AnnualFilingRow,
    BuildInput,
    EventRow,
    FinancialRow,
)
from app.build.verify import (
    PinnedResponses,
)

BACKEND_DIR = Path(__file__).resolve().parents[2]
CURRENCY = {"DART": "KRW", "SEC": "USD"}
DEFAULT_LLM_MODEL = "qwen/qwen3.8-27b"  # D68
DEFAULT_PROMPT_VERSION = PROMPT_VERSION
DEFAULT_EVENT_PROMPT_VERSION = EVENT_PROMPT_VERSION

@dataclass(frozen=True)
class BuildOptions:
    as_of: datetime.date
    source_revision: str
    allow_unapproved: bool = False
    # A preview leaves out filings without approved summaries instead of refusing (D90).
    preview: bool = False
    llm_model: str = DEFAULT_LLM_MODEL
    prompt_version: str = DEFAULT_PROMPT_VERSION
    # Keys event summaries; prompt_version keys annual ones (D78).
    event_prompt_version: str = DEFAULT_EVENT_PROMPT_VERSION


@dataclass
class Bundle:
    rows: dict[str, list[tuple]]
    meta: dict[str, Any]
    report: dict[str, Any]


@dataclass
class _Candidate:
    row: FinancialRow
    company_id: str
    filing_id: str
    filed_on: datetime.date
    period_start: datetime.date
    period_end: datetime.date


@dataclass(frozen=True)
class _Annual:
    filing: AnnualFilingRow
    company_id: str
    year: int
    is_corrected: bool


@dataclass
class _Build:
    data: BuildInput
    options: BuildOptions
    pinned: PinnedResponses
    problems: list[str] = field(default_factory=list)
    annual: dict[str, _Annual] = field(default_factory=dict)  # kept versions, by filing id
    filings: dict[str, tuple] = field(default_factory=dict)
    filing_kinds: dict[str, str] = field(default_factory=dict)
    filing_company: dict[str, str] = field(default_factory=dict)
    events: dict[str, EventRow] = field(default_factory=dict)  # exported, by filing id
    notices: dict[str, tuple] = field(default_factory=dict)  # notices rows, by filing id
    notice_company: dict[str, str] = field(default_factory=dict)
    facts: list[tuple] = field(default_factory=list)
    figures: list[tuple] = field(default_factory=list)
    quarter_figures: list[tuple] = field(default_factory=list)
    sources: list[tuple] = field(default_factory=list)  # summary_sources rows
    faithfulness: faithfulness.RecordIndex = field(default_factory=faithfulness.RecordIndex)
    report: dict[str, Any] = field(default_factory=dict)


def _filing_id(regulator: str, key: str) -> str:
    return f"{regulator.lower()}:{key}"


def _company_id(regulator: str, key: str) -> str:
    return f"{regulator.lower()}:{key}"
