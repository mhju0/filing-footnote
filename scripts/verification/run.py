"""Local workflow. Run through Make to hold the Xcode slot."""

import argparse
import contextlib
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess as sp
import time
from dataclasses import asdict

from cleanenv import scrub
from nightly import candidate
from scope import full_only, plan
from workflow import AUDITS, fingerprint, remaining
from evidence import archive_stale, checkpoints, expected_screens, profile, review

ROOT = Path("build/verification").resolve()
DEVICES = {"phone": "iPhone-17-Pro", "pad": "iPad-Pro-11-inch-M5-12GB"}
RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
BUILD = [
    "-project",
    "ios/Footnote.xcodeproj",
    "-scheme",
    "FootnoteUITests",
    "-derivedDataPath",
    str(ROOT / "dd"),
    "CODE_SIGNING_ALLOWED=NO",
]
SIM = ["xcrun", "simctl"]


def output(*args):
    return sp.check_output(args, text=True).strip()


def files(*args):
    return sp.check_output(["git", *args, "-z"]).decode().rstrip("\0").split("\0")


def changes():
    name = os.getenv("VERIFY_BASE")
    # --end-of-options keeps a value that starts with a dash from being read as an option.
    resolved = sp.run(
        [
            "git",
            "rev-parse",
            "--verify",
            "--quiet",
            "--end-of-options",
            (name or "origin/main") + "^{commit}",
        ],
        capture_output=True,
        text=True,
    )
    if resolved.returncode:
        raise SystemExit(
            f"{name or 'origin/main'} is not a commit in this checkout."
            " Set VERIFY_BASE to a branch, tag or commit, or fetch origin."
        )
    # The resolved commit id is passed on, never the name, so it cannot be read as an option.
    base = resolved.stdout.strip()
    if not name:
        base = output("git", "merge-base", "HEAD", base)
    return sorted(
        set(
            files("diff", "--name-only", "--no-renames", base)
            + files("ls-files", "--others", "--exclude-standard")
        )
        - {""}
    )


def source():
    h = hashlib.sha256()
    paths = files(
        "ls-files",
        "-z",
        "--cached",
        "--others",
        "--exclude-standard",
        "--",
        "ios",
        "contracts",
        "scripts/verification",
        "scripts/check.sh",
    )
    # The development bundle is git-ignored, so it is named here.
    for name in sorted(set(paths + ["ios/Footnote/Resources/footnote.sqlite"])):
        path = Path(name)
        if path.is_file():
            h.update(name.encode() + b"\0" + hashlib.sha256(path.read_bytes()).digest())
    return h.hexdigest()


def save(path, data):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    tmp.replace(path)


def status_time():
    # An ISO date-time also fixes the date the iPad shows; simctl rejects one without
    # milliseconds. It ignores the year and shows the weekday of 2000, so 2000 is the year
    # given. The offset is this Mac's, which the simulator shares, so the status bar reads
    # 9:41 in every time zone.
    return datetime(2000, 1, 9, 9, 41).astimezone().isoformat(timespec="milliseconds")


@contextlib.contextmanager
def simulator(device):
    udid = output(
        *SIM,
        "create",
        f"FootnoteVerify-{os.getpid()}-{device}",
        "com.apple.CoreSimulator.SimDeviceType." + DEVICES[device],
        RUNTIME,
    )
    try:
        sp.run(
            [*SIM, "bootstatus", udid, "-b"], check=True, stdout=sp.DEVNULL, timeout=360
        )
        sp.run(
            [
                *SIM,
                "status_bar",
                udid,
                "override",
                "--time",
                status_time(),
                "--batteryState",
                "charged",
                "--batteryLevel",
                "100",
            ],
            check=True,
        )
        yield udid
    finally:
        sp.run([*SIM, "shutdown", udid])
        sp.run([*SIM, "delete", udid], check=True)


# The only skips a run may contain: the devices they apply to and the reason XCTest
# records. A skip of the same test for another reason counts as skipped.
EXPECTED_SKIPS = {
    "WalkthroughUITests/testWalkthrough": (
        ("phone", "pad"),
        "set TEST_RUNNER_FOOTNOTE_WALKTHROUGH=1",
    ),
    "CoreFlowUITests/testPortraitOpensWithCompanyList": (
        ("phone",),
        "The split view is iPad only.",
    ),
    "CoreFlowUITests/testPortraitSearchOpensTheSelectedFiling": (
        ("phone",),
        "The split view is iPad only.",
    ),
}


def read_results(nodes, device):
    for node in nodes:
        if node["nodeType"] == "Test Case":
            case = node["nodeIdentifier"].removesuffix("()")
            status = node["result"].lower()
            devices, reason = EXPECTED_SKIPS.get(case, ((), ""))
            if (
                status == "skipped"
                and device in devices
                and any(
                    child.get("nodeType") == "Skip Message"
                    and reason in child.get("name", "")
                    for child in node.get("children", [])
                )
            ):
                status = "expected skip"
            yield case, status, node.get("durationInSeconds")
        yield from read_results(node.get("children", []), device)


def invoke(command, env, attempt):
    log = attempt / "run.log"
    with (
        log.open("w") as stream,
        sp.Popen(command, env=env, stdout=stream, stderr=sp.STDOUT) as process,
    ):
        try:
            while True:
                try:
                    return process.wait(timeout=30)
                except sp.TimeoutExpired:
                    if time.time() - log.stat().st_mtime > 600:
                        raise TimeoutError(
                            f"No Xcode progress in ten minutes. See {log}"
                        )
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=30)
                except sp.TimeoutExpired:
                    process.kill()


def execute(job, directory, state, cases, udid):
    attempt = directory / str(time.time_ns())
    attempt.mkdir()
    result = attempt / "tests.xcresult"
    env = {
        k: v
        for k, v in os.environ.items()
        if not k.startswith(("TEST_RUNNER_FOOTNOTE_", "FOOTNOTE_"))
    }
    env.update(
        TEST_RUNNER_FOOTNOTE_AUDIT_ONLY=",".join(job.screens),
        TEST_RUNNER_FOOTNOTE_AUDIT_SHOTS=str(directory / "shots"),
        TEST_RUNNER_FOOTNOTE_CHECKPOINTS=str(directory / "screens"),
    )
    command = [
        "xcodebuild",
        "test-without-building",
        *BUILD,
        "-destination",
        "platform=iOS Simulator,id=" + udid,
        "-resultBundlePath",
        str(result),
        "-parallel-testing-enabled",
        "NO",
        "-test-timeouts-enabled",
        "NO",
        "-testLanguage",
        "en",
        *["-only-testing:FootnoteUITests/" + case for case in cases],
    ]
    start = time.monotonic()
    print(
        f"{job.device}: {len(cases)} tests, {len(job.screens)} screens, {attempt}",
        flush=True,
    )
    entry = dict(
        path=str(attempt.relative_to(directory.parent)), status="running", cases=cases
    )
    state["attempts"].append(entry)
    save(directory / "state.json", state)
    try:
        code = invoke(command, env, attempt)
        entry["exit"] = code
        data = json.loads(
            output(
                "xcrun",
                "xcresulttool",
                "get",
                "test-results",
                "tests",
                "--path",
                result,
            )
        )
        observed = dict.fromkeys(cases, "missing")
        durations = {}
        for case, status, duration in read_results(data["testNodes"], job.device):
            if case not in observed or observed[case] != "missing":
                raise RuntimeError(f"Unexpected or duplicate test {case}")
            observed[case] = status
            durations[case] = duration
        entry["durations"] = durations
        entry["results"] = observed
        combined = state["results"] | observed
        if code and not remaining(job, combined):
            raise RuntimeError(f"Xcode failed outside tests: {attempt}")
        state["results"] = combined
        entry["status"] = "failed" if remaining(job, combined) else "passed"
    except BaseException as error:
        entry.update(status="interrupted", error=repr(error))
        raise
    finally:
        entry["seconds"] = time.monotonic() - start
        save(directory / "state.json", state)


def run_job(job, directory):
    for name in ["shots", "screens"]:
        (directory / name).mkdir(parents=True, exist_ok=True)
    path = directory / "state.json"
    state = (
        json.loads(path.read_text()) if path.exists() else dict(results={}, attempts=[])
    )
    for previous in state["attempts"]:
        if previous.get("status") == "running":
            previous["status"] = "interrupted"
    complete = checkpoints(job, directory)
    for key in expected_screens(job) - complete.keys():
        archive_stale(directory, key)
        (directory / "screens" / key).unlink(missing_ok=True)
        language = "Korean" if key.split()[1] == "ko" else "English"
        mode = (
            "AccessibilitySize"
            if key.endswith(" AX")
            else "Dark"
            if key.endswith(" dark")
            else "Default"
        )
        for case in AUDITS:
            if case.endswith(language + mode):
                state["results"].pop(case, None)
    cases = remaining(job, state["results"])
    if cases:
        with simulator(job.device) as udid:
            if state["attempts"]:
                # A fresh boot under load changes where a fast swipe comes to rest.
                deadline = time.monotonic() + 180
                while (
                    os.getloadavg()[0] > 2 * (os.cpu_count() or 1)
                    and time.monotonic() < deadline
                ):
                    time.sleep(5)
            execute(job, directory, state, cases, udid)
    missing = remaining(job, state["results"])
    state["screenSeconds"] = checkpoints(job, directory)
    state["auditSeconds"] = profile(directory)
    save(path, state)
    count = len(state["screenSeconds"])
    expected = len(expected_screens(job))
    print(
        job.device,
        "outstanding",
        missing,
        "screen checkpoints",
        count,
        "/",
        expected,
        flush=True,
    )
    return not missing and count == expected


def validate_inputs(directory, digest, pinned):
    valid = False
    try:
        valid = source() == digest and (not pinned or candidate() == pinned)
    finally:
        if not valid and directory.exists():
            directory.rename(
                directory.with_name(f"invalid-{directory.name}-{time.time_ns()}")
            )
    if not valid:
        raise SystemExit(
            "Inputs changed during device verification. Evidence isolated."
        )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "level", choices=["changes", "quick", "focused", "regression", "full"]
    )
    parser.add_argument("--plan", action="store_true")
    args = parser.parse_args()
    paths = changes() if args.level in ("changes", "focused", "regression") else []
    if args.level == "focused" and os.getenv("VERIFY_FILES"):
        paths = os.environ["VERIFY_FILES"].split()
    jobs = plan(args.level, paths)
    beyond = full_only(paths) if args.level == "regression" else []
    if args.plan:
        print(
            json.dumps(
                dict(changed=paths, fullOnly=beyond, jobs=list(map(asdict, jobs))),
                indent=2,
            )
        )
        return
    if beyond:
        print(
            f"Regression keeps its fixed scope. {len(beyond)} changed paths are"
            " outside the screen map and need make verify-full:",
            *beyond,
            sep="\n  ",
            flush=True,
        )
    if "xcode" not in os.getenv("HEAVY_HELD", "").split():
        raise SystemExit("Use make verify-" + args.level)
    for key in list(os.environ):
        if key.startswith(("TEST_RUNNER_FOOTNOTE_", "FOOTNOTE_")):
            del os.environ[key]
    # Every child process inherits this environment, and Xcode stores it in build data.
    scrub(os.environ)
    pinned = os.getenv("VERIFY_CANDIDATE")
    if pinned and candidate() != pinned:
        raise SystemExit("Overnight candidate changed while waiting for Xcode")
    started = time.monotonic()
    ROOT.mkdir(parents=True, exist_ok=True)
    exhaustive = args.level == "full" or (bool(jobs) and jobs == plan("full", []))
    sp.run(["scripts/check.sh", *([] if exhaustive else ["--fast"])], check=True)
    if not jobs:
        print(f"Quick checks passed in {time.monotonic() - started:.1f}s")
        return
    digest = source()
    runtime = next(
        r
        for r in json.loads(output(*SIM, "list", "runtimes", "-j"))["runtimes"]
        if r["identifier"] == RUNTIME
    )
    version = [
        output("xcodebuild", "-version"),
        RUNTIME,
        runtime["buildversion"],
        DEVICES,
    ]
    key = fingerprint(jobs[0], digest, version)
    if jobs[1].cases != jobs[0].cases or jobs[1].screens != jobs[0].screens:
        key = fingerprint(jobs[1], key, version)
    run = ROOT / args.level / key
    if os.getenv("VERIFY_FRESH") == "1":
        run = run.with_name(run.name + "-fresh")
        if (run / "report.json").exists() and json.loads(
            (run / "report.json").read_text()
        )["passed"]:
            run.rename(run.with_name(run.name + "-" + str(time.time_ns())))
    run.mkdir(parents=True, exist_ok=True)
    report = dict(
        level=args.level,
        commit=output("git", "rev-parse", "HEAD"),
        source=digest,
        runtime=version,
        jobs=list(map(asdict, jobs)),
        changed=paths,
        passed=False,
    )
    save(run / "report.json", report)
    print("Report", run, flush=True)
    sp.run(
        [
            "xcodebuild",
            "build-for-testing",
            *BUILD,
            "-destination",
            "generic/platform=iOS Simulator",
            "-quiet",
        ],
        check=True,
    )
    bundle = (
        ROOT / "dd/Build/Products/Debug-iphonesimulator/Footnote.app/footnote.sqlite"
    )
    fixture = Path("ios/FootnoteKit/Tests/FootnoteKitTests/Fixtures/footnote.sqlite")
    report["bundle"] = (
        "fixture" if bundle.read_bytes() == fixture.read_bytes() else "development"
    )
    report["setupSeconds"] = time.monotonic() - started
    save(run / "report.json", report)
    passed = True
    for job in jobs:
        if source() != digest or (pinned and candidate() != pinned):
            raise SystemExit("Inputs changed since build. Run verification again.")
        try:
            passed &= run_job(job, run / job.device)
        finally:
            validate_inputs(run / job.device, digest, pinned)
            state = run / job.device / "state.json"
            if state.exists():
                report[job.device] = json.loads(state.read_text())
            save(run / "report.json", report)
    review(run, report, exhaustive)
    report["elapsedSeconds"] = time.monotonic() - started
    report["passed"] = (
        passed and source() == digest and (not pinned or candidate() == pinned)
    )
    save(run / "report.json", report)
    print("Report", run, report["elapsedSeconds"], flush=True)
    if not report["passed"]:
        raise SystemExit(
            "Incomplete coverage, failures or source changes. Inspect report.json."
        )


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    main()
