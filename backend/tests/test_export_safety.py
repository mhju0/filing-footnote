import json
from pathlib import Path

import pytest

from app.build.export import run
from app.build.export_sqlite import validate_outputs
from app.build.model import BuildError, require_reader_decimal


@pytest.mark.parametrize("alias", ["same", "relative", "symlink", "hardlink"])
def test_refusal_preserves_inputs_and_outputs(tmp_path, alias, monkeypatch):
    monkeypatch.chdir(tmp_path)
    source = tmp_path / "approved"
    source.write_text("original")
    report = tmp_path / "alias"
    if alias == "same":
        report = source
    elif alias == "relative":
        report = Path("approved")
    elif alias == "symlink":
        report.symlink_to(source)
    else:
        report.hardlink_to(source)
    with pytest.raises(BuildError):
        validate_outputs(source, report)
    out = tmp_path / "bundle"
    out.write_text("unchanged")
    assert run(["--as-of", "2026-12-05", "--source-revision", "test-dirty",
                "--approved", str(source), "--out", str(out), "--report", str(report)]) == 1
    assert source.read_text() == report.read_text() == "original"
    assert out.read_text() == "unchanged"


def test_reader_decimal_contract():
    vectors = Path(__file__).parents[2] / "contracts" / "decimal-text.json"
    for text, accepted in json.loads(vectors.read_text()).items():
        if accepted:
            assert require_reader_decimal(text) == text
        else:
            with pytest.raises(ValueError):
                require_reader_decimal(text)


def test_invalid_paths_do_not_reach_loading(tmp_path):
    output = tmp_path / "candidate.sqlite"
    pinned = tmp_path / "pinned"
    pinned.mkdir()
    protected = pinned / "data"
    protected.write_text("original")
    for report in [output, tmp_path / "CANDIDATE.sqlite", protected]:
        assert run(["--as-of", "2026-12-05", "--source-revision", "clean",
                    "--pinned", str(pinned), "--out", str(output), "--report", str(report)],
                   load=lambda _: pytest.fail("loaded before path validation")) == 1
    assert protected.read_text() == "original"
