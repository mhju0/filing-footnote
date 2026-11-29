"""Migration 0004 removes the embedding column and its index, matching db/init.sql (D117)."""

from __future__ import annotations

import os
from pathlib import Path

import psycopg
import pytest
from sqlalchemy.engine import make_url

from tests.legacy_schema import legacy_schema_sql

URL = os.environ.get("TEST_DATABASE_URL")
pytestmark = pytest.mark.skipif(not URL, reason="isolated TEST_DATABASE_URL required")
ROOT = Path(__file__).parents[1]
MIGRATIONS = ROOT / "db" / "migrations"

_COLUMNS = """
SELECT column_name, data_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'public' AND table_name = 'filing_chunks'
ORDER BY column_name
"""
_CONSTRAINTS = """
SELECT k.conname, pg_get_constraintdef(k.oid)
FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid
WHERE c.relname = 'filing_chunks' AND c.relnamespace = 'public'::regnamespace
ORDER BY 1
"""
_INDEXES = """
SELECT indexname, indexdef FROM pg_indexes
WHERE schemaname = 'public' AND tablename = 'filing_chunks'
ORDER BY 1
"""


def _shape(db) -> dict[str, list]:
    return {q: db.execute(q).fetchall() for q in (_COLUMNS, _CONSTRAINTS, _INDEXES)}


def test_migration_drops_the_embedding_and_matches_init_sql() -> None:
    url = make_url(URL).set(drivername="postgresql")
    if not (url.database or "").endswith("_test"):
        raise RuntimeError("migration test requires a disposable *_test database")
    drop = (MIGRATIONS / "0004_drop_embeddings.sql").read_text()
    with psycopg.connect(url.render_as_string(hide_password=False), autocommit=True) as db:
        db.execute("DROP SCHEMA public CASCADE; CREATE SCHEMA public")
        db.execute(legacy_schema_sql())
        for name in (
            "0001_normalized_filing_snapshots.sql",
            "0002_event_filings.sql",
            "0003_event_filings_sec.sql",
        ):
            db.execute((MIGRATIONS / name).read_text())
        before = _shape(db)
        assert "embedding" in {row[0] for row in before[_COLUMNS]}
        assert "idx_filing_chunks_embedding" in {row[0] for row in before[_INDEXES]}

        db.execute(drop)
        migrated = _shape(db)
        # Running it again on the migrated database changes nothing.
        db.execute(drop)
        assert _shape(db) == migrated
        assert db.execute("SELECT count(*) FROM pg_extension WHERE extname = 'vector'").fetchone()[0] == 0

        db.execute("DROP SCHEMA public CASCADE; CREATE SCHEMA public")
        db.execute((ROOT / "db/init.sql").read_text())
        assert _shape(db) == migrated
    assert {row[0] for row in migrated[_COLUMNS]} == {
        "chunk_index",
        "content",
        "created_at",
        "filing_id",
        "id",
        "meta",
    }
