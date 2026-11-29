"""The stored pre-snapshot schema, loadable on stock PostgreSQL 16.

tests/fixtures/legacy-schema-v02.sql stays as init.sql was at 7ad0981^, and it creates the
pgvector extension, which stock PostgreSQL does not ship (D117). The replacements below keep
its filing_chunks.embedding column and idx_filing_chunks_embedding index under the same names
with built-in types, so migration 0004 still finds both to drop.
"""

from pathlib import Path

FIXTURE = Path(__file__).parent / "fixtures" / "legacy-schema-v02.sql"

_REPLACEMENTS = (
    ("CREATE EXTENSION IF NOT EXISTS vector;\n", ""),
    ("    embedding vector(1024),\n", "    embedding real[],\n"),
    ("USING hnsw (embedding vector_cosine_ops)", "(embedding)"),
)


def legacy_schema_sql() -> str:
    sql = FIXTURE.read_text()
    for old, new in _REPLACEMENTS:
        if sql.count(old) != 1:
            raise AssertionError(f"{FIXTURE.name} no longer contains {old!r} exactly once")
        sql = sql.replace(old, new)
    return sql
