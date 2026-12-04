"""Golden check for the bundle export: same fixture in, same rows out.

The test builds the FootnoteKit fixture bundle through the real exporter
(:func:`tests.footnotekit_fixture.write_fixture`) and compares every table, row for row, with
``tests/fixtures/export_golden/bundle_rows.jsonl``. A refactor of ``app/build/export.py`` that
changes nothing leaves the file as it is. When a change is meant to alter the export, rewrite
the golden file and review the diff:

    cd backend && python -m tests.test_export_golden
"""

from __future__ import annotations

import json
import sqlite3
import tempfile
from pathlib import Path

from app.build.bundle import TABLES
from tests.footnotekit_fixture import write_fixture

GOLDEN = Path(__file__).resolve().parent / "fixtures" / "export_golden" / "bundle_rows.jsonl"


def dump_rows(path: Path) -> list[str]:
    """One JSON line per row: build_meta first, then the tables by name. Rows are sorted by
    their own text, so the dump does not depend on SQLite's row order."""
    lines = []
    with sqlite3.connect(f"file:{path}?mode=ro", uri=True) as connection:
        for table in ["build_meta", *sorted(TABLES)]:
            cursor = connection.execute(f"SELECT * FROM {table}")
            columns = [d[0] for d in cursor.description]
            rows = sorted(
                json.dumps(dict(zip(columns, row, strict=True)), ensure_ascii=False,
                           sort_keys=True) for row in cursor.fetchall())  # fmt: skip
            lines.extend(f'{{"table": "{table}", "row": {row}}}' for row in rows)
    return lines


def build_dump(directory: Path) -> list[str]:
    out = directory / "footnote.sqlite"
    write_fixture(out)
    return dump_rows(out)


def test_export_matches_the_golden_rows(tmp_path) -> None:
    actual = build_dump(tmp_path)
    expected = GOLDEN.read_text(encoding="utf-8").splitlines()
    assert len(actual) == len(expected), (len(actual), len(expected))
    for number, (got, want) in enumerate(zip(actual, expected, strict=True), start=1):
        assert got == want, f"golden line {number} differs:\n  got:  {got}\n  want: {want}"


def test_golden_covers_every_table() -> None:
    seen = {json.loads(line)["table"] for line in GOLDEN.read_text(encoding="utf-8").splitlines()}
    assert seen == {"build_meta", *TABLES}


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        GOLDEN.write_text("\n".join(build_dump(Path(directory))) + "\n", encoding="utf-8")
    print(f"wrote {GOLDEN}")
