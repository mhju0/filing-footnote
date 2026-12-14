"""Keep human approval separate from automated XCTest results."""

import json
import os
from pathlib import Path
import re
import subprocess as sp
import time
from workflow import Job


def expected_screens(job):
    keys = set()
    for method in job.cases:
        if "/testAudit" not in method:
            continue
        language = "ko" if "Korean" in method else "en"
        suffix = (
            " AX"
            if method.endswith("Size")
            else " dark"
            if method.endswith("Dark")
            else ""
        )
        keys.update(f"{screen} {language}{suffix}" for screen in job.screens)
    return keys


def image_key(path):
    match = re.fullmatch(r"(.+)-(ko|en)(-AX|-dark)?-[0-9]+(?:-retry)?", path.stem)
    if match:
        name, language, mode = match.groups()
        return name + " " + language + (mode or "").replace("-", " ")
    match = re.fullmatch(r"quarter-source-(ko|en)-(light|dark)-(default|AX)", path.stem)
    if match:
        return "quarter-figure " + match[1] + (" dark" if match[2] == "dark" else "")
    return None


def archive_stale(directory, key):
    archive = directory / "superseded" / str(time.time_ns())
    for path in (directory / "shots").glob("*"):
        if image_key(path) == key:
            archive.mkdir(parents=True, exist_ok=True)
            path.rename(archive / path.name)


def checkpoints(job, directory):
    timings = {}
    shots = directory / "shots"
    required = {}
    for path in shots.glob("*.txt"):
        key = image_key(path)
        if key:
            required.setdefault(key, set()).add(path.with_suffix(".png").name)
    manifest = directory / "images.json"
    previous = json.loads(manifest.read_text()) if manifest.exists() else {}
    for key in expected_screens(job):
        stamp = directory / "screens" / key
        if not stamp.exists():
            continue
        names = required.get(key, set()) | {key.replace(" ", "-") + "-0.png"}
        if (
            key.startswith("quarter-figure ")
            and not key.endswith(" AX")
            and (job.device == "pad" or " ko" in key)
        ):
            language = key.split()[1]
            theme = "dark" if key.endswith(" dark") else "light"
            names.update(
                f"quarter-source-{language}-{theme}-{size}.png"
                for size in ("default", "AX")
            )
        if previous.get(key, {}).get("stamp") == stamp.read_text():
            names.update(previous[key]["files"])
        if all(
            (shots / name).is_file() and (shots / name).stat().st_size for name in names
        ):
            previous[key] = dict(stamp=stamp.read_text(), files=sorted(names))
            timings[key] = float(stamp.read_text())
    temp = manifest.with_suffix(".tmp")
    temp.write_text(json.dumps(previous, indent=2))
    temp.replace(manifest)
    return timings


def profile(directory):
    seconds = {}
    for log in directory.glob("*/run.log"):
        for match in re.finditer(
            r"AUDIT-TIME\|(.+?) #\d+ (.+?): ([\d.]+)", log.read_text(errors="replace")
        ):
            screen, audit, duration = match.groups()
            key = screen + " / " + audit
            seconds[key] = seconds.get(key, 0) + float(duration)
    return dict(sorted(seconds.items(), key=lambda item: -item[1]))


def compare(run, device, baseline, binary, full, selected=()):
    current = run / device / "shots"
    previous = baseline / device / "shots"
    delta = run / device / "differences"
    delta.mkdir(exist_ok=True)
    rows = {}
    if previous.exists():
        output = sp.check_output([binary, previous, current, delta], text=True)
        rows = dict(line.split("\t") for line in output.splitlines())
        for path in previous.glob("*.png"):
            if full or image_key(path) in selected:
                rows.setdefault(path.name, "missing")
    else:
        rows = {path.name: "new" for path in sorted(current.glob("*.png"))}
    lines = []
    for name, status in rows.items():
        if status == "unchanged":
            continue
        links = []
        for label, folder in (
            ("Before", previous),
            ("Current", current),
            ("Difference", delta),
        ):
            if (folder / name).exists() and (
                folder != delta or status.endswith("changed pixels")
            ):
                links.append(f"[{label}](<{os.path.relpath(folder / name, run)}>)")
        lines.append(f"- {device} {name} · {status} · " + " · ".join(links))
    return rows, lines


def manual_findings(directory):
    return [
        {
            "log": str(log.relative_to(directory.parent)),
            "line": number,
            "issue": line.split("AUDIT-MANUAL|", 1)[1],
        }
        for log in sorted(directory.glob("*/run.log"))
        for number, line in enumerate(log.read_text(errors="replace").splitlines(), 1)
        if "AUDIT-MANUAL|" in line
    ]


def review(run, report, full):
    root = run.parent.parent
    baseline = root / "approved"
    if baseline.exists():
        metadata = json.loads((baseline / "report.json").read_text())
        if (
            not metadata["passed"]
            or metadata["runtime"] != report["runtime"]
            or metadata.get("level") != "full"
        ):
            raise ValueError("Use a passing full baseline for this runtime")
    binary = root / "compare"
    source = Path(__file__).with_name("compare.swift")
    if baseline.exists() and (
        not binary.exists() or binary.stat().st_mtime < source.stat().st_mtime
    ):
        sp.run(["swiftc", "-O", source, "-o", binary], check=True)
    lines = ["# Visual review", "", "Owner approval pending.", ""]
    report["visual"] = {}
    report["manual"] = {}
    for device in ("phone", "pad"):
        job = next(Job(**item) for item in report["jobs"] if item["device"] == device)
        rows, entries = compare(
            run, device, baseline, binary, full, expected_screens(job)
        )
        report["visual"][device] = rows
        findings = manual_findings(run / device)
        report["manual"][device] = findings
        if findings:
            lines.extend(
                [f"## {device} · Accessibility findings for manual review", ""]
            )
            for item in findings:
                lines.append(
                    f"- {item['issue']} · [Attempt {Path(item['log']).parent.name}, line {item['line']}](<{item['log']}>)"
                )
            lines.append("")
        lines.extend(
            [
                f"## {device} · {len(entries)} of {len(rows)} require inspection",
                "",
                *entries,
                "",
            ]
        )
    (run / "review.md").write_text("\n".join(lines))
