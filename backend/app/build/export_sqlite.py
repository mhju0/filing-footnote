"""Write a verified export and its report to disk."""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import sqlite3
import tempfile
import unicodedata
from pathlib import Path
from typing import Any

from app.build.bundle import (
    BUILD_META_COLUMNS,
    INSERT_ORDER,
    SCHEMA,
    TABLES,
    content_sha256,
)
from app.build.export_state import Bundle
from app.build.model import (
    DECIMAL_VALUE_KINDS,
    BuildError,
    require_reader_decimal,
)


def report_path_for(out: Path) -> Path:
    return out.with_name(f"{out.stem}.report.json")


def _check_decimals(rows: dict[str, list[tuple]]) -> None:
    """Every stored decimal is canonical; anything else stops the write."""
    problems = []
    for table in ("figures", "quarter_figures"):
        value = TABLES[table][0].index("value")
        for row in rows[table]:
            try:
                require_reader_decimal(row[value])
            except ValueError as exc:
                problems.append(f"{row[0]}: {exc}")
    columns = TABLES["filing_facts"][0]
    kind, text = columns.index("value_kind"), columns.index("value_text")
    for row in rows["filing_facts"]:
        if row[kind] in DECIMAL_VALUE_KINDS:
            try:
                require_reader_decimal(row[text])
            except ValueError as exc:
                problems.append(f"{row[0]}#{row[1]}: {exc}")
    if problems:
        raise BuildError(problems)


def validate_outputs(
    out: Path, report: Path, inputs: tuple[Path, ...] = (), pinned: tuple[Path, ...] = ()
) -> None:
    """Check before entering any cleanup block, including on a refused release."""

    def canonical(path: Path) -> Path:
        return Path(unicodedata.normalize("NFC", str(path.resolve())).casefold())

    def aliases(a: Path, b: Path) -> bool:
        if canonical(a) == canonical(b):
            return True
        try:
            return a.samefile(b)
        except FileNotFoundError:
            return False

    if aliases(out, report) or canonical(out) in canonical(report).parents or (
        canonical(report) in canonical(out).parents
    ):
        raise BuildError(["bundle and report paths collide"])
    for path in (out, report):
        if path.is_symlink() or (path.exists() and not path.is_file()):
            raise BuildError([f"expected a regular output file: {path}"])
        if any(aliases(path, source) for source in inputs):
            raise BuildError([f"output collides with an input: {path}"])

    outputs = {canonical(out), canonical(report)}
    linked = [p for p in (out, report) if p.exists() and p.stat().st_nlink > 1]
    pending = list(pinned)
    visited: set[tuple[int, int]] = set()
    while pending:
        root = pending.pop()
        resolved = canonical(root)
        if any(path.is_relative_to(resolved) for path in outputs):
            raise BuildError([f"output collides with pinned data under {root}"])
        try:
            info = root.stat()
        except FileNotFoundError:
            continue
        identity = info.st_dev, info.st_ino
        if identity in visited:
            continue
        visited.add(identity)
        with os.scandir(root) as entries:
            for entry in entries:
                path = Path(entry.path)
                if entry.is_dir():
                    pending.append(path)
                elif (entry.is_symlink() and canonical(path) in outputs) or any(
                    output.samefile(path) for output in linked if path.exists()
                ):
                    raise BuildError([f"output aliases pinned data: {path}"])


def remove_outputs(out: Path, report_path: Path) -> None:
    """A failed build leaves no bundle or report at the output paths, not even an old one."""
    for path in (out, report_path):
        path.unlink(missing_ok=True)


def _write_sqlite(bundle: Bundle, path: Path) -> dict[str, Any]:
    connection = sqlite3.connect(path)
    try:
        connection.execute("PRAGMA foreign_keys = ON")
        connection.executescript(SCHEMA)
        for table in INSERT_ORDER:
            columns = TABLES[table][0]
            marks = ", ".join("?" for _ in columns)
            connection.executemany(
                f"INSERT INTO {table} ({', '.join(columns)}) VALUES ({marks})",
                bundle.rows[table],
            )
        meta = {
            **bundle.meta,
            "content_sha256": content_sha256(connection, bundle.meta["aligner_version"]),
        }
        connection.execute(
            f"INSERT INTO build_meta ({', '.join(BUILD_META_COLUMNS)}) "
            f"VALUES ({', '.join('?' for _ in BUILD_META_COLUMNS)})",
            [meta[c] for c in BUILD_META_COLUMNS],
        )
        connection.commit()
    finally:
        connection.close()
    return meta


def write_bundle(bundle: Bundle, out: Path, report_path: Path | None = None) -> dict[str, Any]:
    """Write the file and its report together; on any failure leave neither behind.

    Both files are completed in a fresh directory beside ``out``, then moved into place: the
    old report goes first, so no moment pairs a new bundle with an old report.
    """
    report_path = report_path or report_path_for(out)
    validate_outputs(out, report_path)
    try:
        _check_decimals(bundle.rows)
        out.parent.mkdir(parents=True, exist_ok=True)
        report_path.parent.mkdir(parents=True, exist_ok=True)
        staging = Path(tempfile.mkdtemp(prefix=f".{out.name}.", dir=out.parent))
        try:
            staged, staged_report = staging / "bundle.sqlite", staging / "report.json"
            meta = _write_sqlite(bundle, staged)
            data = staged.read_bytes()
            report = {
                **bundle.report,
                "build_meta": meta,
                "mode": (
                    "development"
                    if meta["allow_unapproved"]
                    else "preview" if meta["preview"] else "release"
                ),
                "file": {
                    "name": out.name,
                    "sha256": hashlib.sha256(data).hexdigest(),
                    "size_bytes": len(data),
                },
            }
            staged_report.write_text(
                json.dumps(report, sort_keys=True, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
            report_path.unlink(missing_ok=True)
            os.replace(staged, out)
            os.replace(staged_report, report_path)
        finally:
            shutil.rmtree(staging, ignore_errors=True)
    except BaseException:
        remove_outputs(out, report_path)
        raise
    return report
