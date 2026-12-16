"""Contract tests for the database representation of Normalized Filings."""

import re
from pathlib import Path

from app.db.models import Base, Filing, Financial

INIT_SQL = Path(__file__).resolve().parents[1] / "db" / "init.sql"


def _split_top_level(body: str) -> list[str]:
    """Split a CREATE TABLE body on the commas that are not inside parentheses."""
    parts, depth, start = [], 0, 0
    for index, char in enumerate(body):
        depth += (char == "(") - (char == ")")
        if char == "," and depth == 0:
            parts.append(body[start:index])
            start = index + 1
    return [part.strip() for part in [*parts, body[start:]] if part.strip()]


def _init_sql_columns() -> dict[str, dict[str, bool]]:
    """Each table in init.sql with its columns and whether each one accepts NULL."""
    sql = re.sub(r"--[^\n]*", "", INIT_SQL.read_text(encoding="utf-8"))
    tables = {}
    for name, body in re.findall(r"CREATE TABLE IF NOT EXISTS (\w+) \((.*?)\n\);", sql, re.S):
        columns = {}
        for part in _split_top_level(body):
            first = part.split()[0]
            if first.upper() in ("UNIQUE", "PRIMARY", "FOREIGN", "CHECK", "CONSTRAINT"):
                continue
            columns[first] = not re.search(r"NOT NULL|PRIMARY KEY", part, re.I)
        tables[name] = columns
    return tables


def test_init_sql_and_models_declare_the_same_tables_columns_and_nullability() -> None:
    # A fresh database comes from init.sql and the code reads through the models, so a
    # column added to one and not the other fails only at run time.
    models = {
        table.name: {column.name: bool(column.nullable) for column in table.columns}
        for table in Base.metadata.sorted_tables
    }
    declared = _init_sql_columns()
    assert len(declared) >= 6
    assert declared == models


def test_financial_fact_identity_is_filing_scoped_and_citation_anchor_is_required() -> None:
    filing_id = Financial.__table__.c.filing_id
    assert filing_id.nullable is False
    assert next(iter(filing_id.foreign_keys)).ondelete == "CASCADE"

    unique_columns = {
        tuple(column.name for column in constraint.columns)
        for constraint in Financial.__table__.constraints
        if constraint.__class__.__name__ == "UniqueConstraint"
    }
    assert ("filing_id", "period", "metric") in unique_columns
    assert ("company_id", "period", "metric", "source") not in unique_columns


def test_schema_preserves_honest_period_semantics_scale_and_index_readiness() -> None:
    columns = Financial.__table__.c
    assert columns.period_kind.nullable is False
    assert columns.period_start.nullable is True
    assert columns.period_end.nullable is True
    assert columns.scale.nullable is False
    assert Filing.__table__.c.indexed_at.nullable is True
