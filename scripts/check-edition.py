"""Reconcile the December verification sample against exact bilingual approval rows."""
import json
from collections import Counter
from contextlib import closing
from pathlib import Path
import sqlite3
import sys

from app.build import faithfulness, summaries
from app.build.approve import row_approval_sha256


def check(path: Path) -> None:
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro&immutable=1", uri=True)) as db:
        db.row_factory = sqlite3.Row
        meta = db.execute(
            "SELECT schema_version, data_as_of, (SELECT count(*) FROM companies), "
            "(SELECT count(*) FROM filings), (SELECT count(*) FROM summary_sources) FROM build_meta"
        ).fetchone()
        if tuple(meta) != (5, "2026-12-05", 18, 211, 1848):
            sys.exit("Unexpected edition or source coverage")
        filings = {row[0] for row in db.execute("SELECT id FROM filings")}
        selected = {
            (row["filing_id"], row["lang"], row["section"], row["input_sha256"]): dict(row)
            for row in db.execute("SELECT * FROM filing_summaries")
        }
    index = faithfulness.load_index()
    historical = Counter()
    matched = set()
    for line in summaries.APPROVED_PATH.read_text(encoding="utf-8").splitlines():
        row = json.loads(line)
        key = row["filing_id"], row["lang"], row["section"], row["input_sha256"]
        if row_approval_sha256(row) != row["approved_sha256"]:
            sys.exit(f"Approval hash mismatch for {key[:3]}")
        if key in selected:
            if faithfulness.row_lines(selected[key]) != faithfulness.row_lines(row):
                sys.exit(f"Approval text mismatch for {key[:3]}")
            matched.add(key)
        for n, text in enumerate(faithfulness.row_lines(row), 1):
            ref = (*key[:3], n)
            record = index.current(ref, text, key[-1])
            if record is None:
                sys.exit(f"Missing or stale alignment for {ref}")
            if record["verdict"] == faithfulness.NO_SOURCE:
                historical[key[0]] += 1
    if len(historical) != 22 or set(historical.values()) != {6}:
        sys.exit("Expected six missing-source lines each for 22 historical filings")
    if matched != set(selected) or len(matched) != 464 or historical.keys() & filings:
        sys.exit("Approval or historical source reconciliation failed")
    print(len(matched), "approved rows,", sum(historical.values()), "out-of-edition lines in",
          len(historical), "filings")


check(Path(sys.argv[1]))
