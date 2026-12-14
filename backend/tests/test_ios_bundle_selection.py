"""Exercise the Xcode copy phase against an obsolete local file and explicit build inputs."""

import os
import shutil
import sqlite3
import subprocess
from pathlib import Path

import pytest

IOS = Path(__file__).resolve().parents[2] / "ios"
COPY_PHASE = IOS / "scripts" / "copy-bundle.sh"
pytestmark = pytest.mark.skipif(not Path("/usr/bin/sqlite3").exists(), reason="needs the Xcode phase's SQLite CLI")


@pytest.mark.parametrize(
    ("configuration", "explicit", "schema", "flags", "channel", "expected"),
    [
        ("Debug", False, 3, (1, 0), "appstore", "fixture"),
        ("Debug", False, None, (1, 0), "appstore", "fixture"),
        ("Debug", True, None, (0, 0), "appstore", "error"),
        ("Debug", True, 3, (1, 0), "appstore", "error"),
        ("Debug", False, 4, (0, 1), "appstore", "source"),
        ("Release", False, 3, (0, 0), "appstore", "error"),
        ("Release", False, 5, (1, 0), "testflight", "error"),
        ("Release", True, 5, (0, 1), "appstore", "error"),
        ("Release", True, 5, (0, 1), "testflight", "source"),
        ("Release", True, 5, (0, 0), "appstore", "source"),
    ],
)
def test_selects_bundle(tmp_path, configuration, explicit, schema, flags, channel, expected):
    run_selection(tmp_path, configuration, explicit, schema, flags, channel, expected)


@pytest.mark.parametrize(
    ("configuration", "explicit", "damage", "expected"),
    [
        ("Debug", False, "metadata only", "fixture"),
        ("Debug", True, "missing column", "error"),
        ("Release", True, "metadata only", "error"),
        ("Release", False, "missing column", "error"),
    ],
)
def test_incomplete_schema(tmp_path, configuration, explicit, damage, expected):
    run_selection(tmp_path, configuration, explicit, 5, (0, 0), "appstore", expected, damage)


def run_selection(tmp_path, configuration, explicit, schema, flags, channel, expected, damage=None):
    source = tmp_path / "Footnote/Resources/footnote.sqlite"
    fixture = tmp_path / "FootnoteKit/Tests/FootnoteKitTests/Fixtures/footnote.sqlite"
    fixture.parent.mkdir(parents=True)
    fixture.symlink_to(IOS / fixture.relative_to(tmp_path))
    if schema is not None:
        source.parent.mkdir(parents=True)
        if damage != "metadata only":
            shutil.copyfile(fixture, source)
        with sqlite3.connect(source) as db:
            if damage == "metadata only":
                db.execute("CREATE TABLE build_meta(schema_version, allow_unapproved, preview)")
                db.execute("INSERT INTO build_meta VALUES (?, ?, ?)", (schema, *flags))
            else:
                if schema == 4:
                    db.execute("DROP TABLE summary_sources")
                    db.execute("ALTER TABLE build_meta DROP COLUMN aligner_version")
                if damage == "missing column":
                    db.execute("ALTER TABLE filings DROP COLUMN title_original")
                db.execute("UPDATE build_meta SET schema_version=?, allow_unapproved=?, preview=?", (schema, *flags))
    env = {
        **os.environ,
        "SRCROOT": str(tmp_path),
        "TARGET_BUILD_DIR": str(tmp_path / "output"),
        "UNLOCALIZED_RESOURCES_FOLDER_PATH": "Footnote.app",
        "CONFIGURATION": configuration,
        "FOOTNOTE_CHANNEL": channel,
        "FOOTNOTE_BUNDLE": str(source) if explicit else "",
    }
    result = subprocess.run(["/bin/bash", str(COPY_PHASE)], env=env, capture_output=True, text=True)
    output = tmp_path / "output/Footnote.app/footnote.sqlite"
    if expected == "error":
        assert result.returncode != 0 and not output.exists()
    else:
        assert result.returncode == 0, result.stdout + result.stderr
        assert output.read_bytes() == (source if expected == "source" else fixture).read_bytes()
        if configuration == "Debug":
            assert "Footnote Debug bundle" in result.stdout
            assert ("using the FootnoteKit development fixture" in result.stdout) == (expected == "fixture")
