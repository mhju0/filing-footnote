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


def test_protects_implicit_acceptances_before_dirty_release_cleanup(tmp_path, monkeypatch):
    from app.build import faithfulness

    accepted = tmp_path / "accepted.jsonl"
    accepted.write_text("owner decision")
    monkeypatch.setattr(faithfulness, "ACCEPTED_PATH", accepted)
    assert run(["--as-of", "2026-12-05", "--source-revision", "refused-dirty",
                "--out", str(tmp_path / "bundle"), "--report", str(accepted)]) == 1
    assert accepted.read_text() == "owner decision"


def test_protects_pinned_links_in_both_directions(tmp_path):
    pinned = tmp_path / "pins"
    pinned.mkdir()
    external = tmp_path / "external"
    external.write_text("evidence")
    link = pinned / "link"
    link.symlink_to(external)
    hardlink = tmp_path / "hardlink"
    hardlink.hardlink_to(external)
    (pinned / "original").hardlink_to(external)
    for path in (link, external, hardlink):
        with pytest.raises(BuildError):
            validate_outputs(path, tmp_path / "report", pinned=(pinned,))
    assert link.is_symlink() and link.read_text() == "evidence"


def test_implicit_report_cannot_replace_an_input(tmp_path):
    approved = tmp_path / "edition.report.json"
    approved.write_text("original")
    assert run(["--as-of", "2026-12-05", "--source-revision", "refused-dirty",
                "--approved", str(approved), "--out", str(tmp_path / "edition.sqlite")]) == 1
    assert approved.read_text() == "original"


def test_symlinked_parent_and_missing_outputs_collide(tmp_path):
    alias = tmp_path / "alias"
    alias.symlink_to(tmp_path, target_is_directory=True)
    with pytest.raises(BuildError):
        validate_outputs(tmp_path / "new", alias / "new")


def test_nested_pin_links_and_cycles_are_checked_before_cleanup(tmp_path):
    pins = tmp_path / "pins"
    pins.mkdir()
    external = tmp_path / "external"
    external.mkdir()
    (pins / "sec").symlink_to(external, target_is_directory=True)
    (external / "back").symlink_to(pins, target_is_directory=True)
    response = tmp_path / "evidence.json"
    response.write_text("unchanged")
    (external / "response").symlink_to(response)
    report = tmp_path / "report"
    report.write_text("unchanged")
    assert run(["--as-of", "2026-12-05", "--source-revision", "refused-dirty",
                "--pinned", str(pins), "--out", str(response), "--report", str(report)]) == 1
    assert response.read_text() == report.read_text() == "unchanged"
    validate_outputs(tmp_path / "other", report, pinned=(pins,))


@pytest.mark.parametrize("flag", ["--out", "--report"])
def test_refused_export_preserves_reviewed_event_receipts(tmp_path, monkeypatch, flag):
    from app.build import model

    receipt = tmp_path / "reviewed-event-receipts.json"
    receipt.write_text("owner decision")
    monkeypatch.setattr(model, "REVIEWED_EVENT_RECEIPTS", receipt)
    output = receipt if flag == "--out" else tmp_path / "bundle"
    report = receipt if flag == "--report" else tmp_path / "report"
    assert run(["--as-of", "2026-12-05", "--source-revision", "refused-dirty",
                "--out", str(output), "--report", str(report)]) == 1
    assert receipt.read_text() == "owner decision"


def test_custom_pins_do_not_expose_default_snapshot_to_cleanup(tmp_path, monkeypatch):
    from app.build import export

    default = tmp_path / "default"
    default.mkdir()
    response = default / "response"
    response.write_text("evidence")
    monkeypatch.setattr(export, "DEFAULT_PINNED_DIR", default)
    assert run(["--as-of", "2026-12-05", "--source-revision", "refused-dirty",
                "--pinned", str(tmp_path / "custom"), "--out", str(response)]) == 1
    assert response.read_text() == "evidence"
