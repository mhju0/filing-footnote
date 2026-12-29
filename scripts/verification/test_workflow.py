from pathlib import Path
import unittest
from workflow import SCREENS, AUDITS, remaining, fingerprint, tests
from run import plan


class Workflow(unittest.TestCase):
    def test_selection(self):
        self.assertFalse(plan("changes", ["backend/app/ingest.py"]))
        for path in [
            "ios/Footnote/Components/Theme.swift",
            "ios/Footnote/Screens/AboutView.swift",
            "ios/Footnote/Screens/FigureScreens.swift",
            "unknown",
            "contracts/a.json",
        ]:
            self.assertEqual(plan("changes", [path]), plan("full", []))
        focused = plan("changes", ["ios/Footnote/Screens/CompanyPageView.swift"])
        self.assertEqual({j.device for j in focused}, {"phone", "pad"})
        self.assertIn("find", focused[0].screens)
        self.assertIn("notices", focused[0].screens)
        self.assertNotIn("about", focused[0].screens)
        self.assertTrue(any("testCoreFlowKorean" in t for t in focused[0].cases))

    def test_coverage(self):
        self.assertGreaterEqual(len(SCREENS), 33)
        self.assertEqual(len(AUDITS), 6)
        for device in ("phone", "pad"):
            jobs = [j for j in plan("full", []) if j.device == device]
            cases = [t for j in jobs for t in j.cases]
            self.assertCountEqual(cases, tests())
            self.assertTrue(all(set(j.screens) == set(SCREENS) for j in jobs))
            regression = [j for j in plan("regression", []) if j.device == device]
            self.assertTrue(set().union(*(j.cases for j in regression)) <= set(cases))

    def test_resume(self):
        job = plan("full", [])[0]
        key = fingerprint(job, "source", "runtime")
        self.assertNotEqual(key, fingerprint(job, "changed", "runtime"))
        self.assertNotEqual(key, fingerprint(job, "source", "changed"))
        self.assertNotEqual(key, fingerprint(plan("full", [])[-1], "source", "runtime"))
        self.assertEqual(
            remaining(job, {job.cases[0]: "failed", job.cases[1]: "passed"}),
            [t for t in job.cases if t != job.cases[1]],
        )

    def test_cases_are_real(self):
        from workflow import CORE, ROUTES

        inventory = tests()
        self.assertFalse(set(CORE) - {case.split("/")[1] for case in inventory})
        self.assertEqual(len(inventory), len(set(inventory)))
        for name in ROUTES:
            for job in plan("changes", ["ios/Footnote/Screens/" + name + ".swift"]):
                self.assertTrue(set(job.cases) <= set(inventory))
                self.assertTrue(set(job.screens) <= set(SCREENS))

    def test_missing_evidence(self):
        import tempfile
        from pathlib import Path
        from evidence import checkpoints, expected_screens

        job = plan("full", [])[0]
        self.assertEqual(len(expected_screens(job)), len(SCREENS) * 6)
        with tempfile.TemporaryDirectory() as root:
            folder = Path(root)
            (folder / "screens").mkdir()
            (folder / "shots").mkdir()
            (folder / "screens/company ko").write_text("12.5")
            self.assertFalse(checkpoints(job, folder))
            (folder / "shots/company-ko-0.png").write_bytes(b"data")
            for suffix in ("png", "txt"):
                (folder / f"shots/company-ko-1.{suffix}").write_bytes(b"data")
            self.assertEqual(checkpoints(job, folder), {"company ko": 12.5})
            for suffix in ("png", "txt"):
                (folder / f"shots/company-ko-1.{suffix}").unlink()
            self.assertFalse(checkpoints(job, folder))

    def test_unexpected_skip(self):
        from run import EXPECTED_SKIPS, read_results

        def result(case, device, reason):
            node = dict(
                nodeType="Test Case",
                nodeIdentifier=case + "()",
                result="Skipped",
                children=[dict(nodeType="Skip Message", name="Test skipped - " + reason)]
                if reason
                else [],
            )
            return list(read_results([node], device))[0][1]

        case = "CoreFlowUITests/testPortraitOpensWithCompanyList"
        reason = "The split view is iPad only."
        self.assertEqual(result(case, "phone", reason), "expected skip")
        self.assertEqual(result(case, "pad", reason), "skipped")
        self.assertEqual(result(case, "phone", "The fixture is missing."), "skipped")
        self.assertEqual(result(case, "phone", ""), "skipped")
        self.assertEqual(result(AUDITS[0], "phone", reason), "skipped")
        sources = "".join(
            path.read_text() for path in Path("ios/FootnoteUITests").glob("*.swift")
        )
        for name, (_, expected) in EXPECTED_SKIPS.items():
            self.assertIn(name, tests())
            self.assertIn(expected, sources)

    def test_status_bar_time_fixes_the_date_in_every_zone(self):
        import os
        import time
        from unittest.mock import patch
        from run import status_time

        zones = {
            "America/Los_Angeles": "-08:00",
            "Asia/Seoul": "+09:00",
            "UTC": "+00:00",
        }
        try:
            for zone, offset in zones.items():
                with patch.dict(os.environ, {"TZ": zone}):
                    time.tzset()
                    self.assertEqual(status_time(), "2000-01-09T09:41:00.000" + offset)
        finally:
            time.tzset()

    def test_simulator_shows_the_fixed_time(self):
        from unittest.mock import patch
        import run

        with (
            patch.object(run, "output", return_value="UDID"),
            patch.object(run.sp, "run") as calls,
            run.simulator("pad"),
        ):
            pass
        override = next(
            call.args[0] for call in calls.call_args_list if "override" in call.args[0]
        )
        self.assertEqual(override[override.index("--time") + 1], run.status_time())

    def test_schedule(self):
        from nightly import config

        self.assertEqual(config()["StartCalendarInterval"], {"Hour": 0, "Minute": 30})
        self.assertEqual(config()["ProgramArguments"][-1], "run")

    def test_visual_diff(self):
        import shutil
        import subprocess
        import tempfile
        from pathlib import Path
        from evidence import compare

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            baseline = root / "baseline"
            current = root / "current"
            for directory in [baseline, current]:
                shots = directory / "phone/shots"
                shots.mkdir(parents=True)
                shutil.copy("docs/design/logos/mark_light.png", shots / "same.png")
                shutil.copy(shots / "same.png", shots / "changed.png")
            shutil.copy("docs/design/logos/mark_dark.png", shots / "changed.png")
            shutil.copy(shots / "same.png", shots / "new.png")
            shutil.copy(shots / "same.png", baseline / "phone/shots/removed.png")
            binary = root / "compare"
            subprocess.run(
                ["swiftc", "-O", "scripts/verification/compare.swift", "-o", binary],
                check=True,
            )
            rows, links = compare(current, "phone", baseline, binary, True)
            self.assertEqual(rows["same.png"], "unchanged")
            self.assertEqual(rows["new.png"], "new")
            self.assertEqual(rows["removed.png"], "missing")
            self.assertTrue(rows["changed.png"].endswith("changed pixels"))
            self.assertTrue((current / "phone/differences/changed.png").exists())
            self.assertEqual(len(links), 3)

    def test_interruption_preserves_history(self):
        import json
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        from run import execute

        job = plan("regression", [])[0]
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch("run.invoke", side_effect=TimeoutError("timeout")),
        ):
            folder = Path(tmp)
            with self.assertRaises(TimeoutError):
                execute(job, folder, dict(results={}, attempts=[]), job.cases, "test")
            state = json.loads((folder / "state.json").read_text())
            self.assertEqual(state["attempts"][0]["status"], "interrupted")
            self.assertFalse(state["results"])

    def test_superseded_retry(self):
        import tempfile
        from pathlib import Path
        from evidence import archive_stale, image_key

        with tempfile.TemporaryDirectory() as root:
            folder = Path(root)
            shots = folder / "shots"
            shots.mkdir()
            stale = shots / "company-ko-2-retry.txt"
            current = shots / "company-ko-dark-2.png"
            stale.touch()
            current.touch()
            archive_stale(folder, "company ko")
            self.assertFalse(stale.exists())
            self.assertTrue(current.exists())
            self.assertEqual(image_key(current), "company ko dark")
            self.assertEqual(
                image_key(Path("quarter-source-en-dark-AX.png")),
                "quarter-figure en dark",
            )

    def test_nightly_requires_clean_main(self):
        from unittest.mock import patch
        from nightly import candidate

        for calls, expected in [
            (["feature\n"], None),
            (["main\n", " M edit\n"], None),
            (["main\n", "", "abc\n"], "abc"),
        ]:
            with patch("nightly.sp.check_output", side_effect=calls):
                self.assertEqual(candidate(), expected)

    def test_changed_build_inputs_isolate_evidence(self):
        from pathlib import Path
        import tempfile
        from unittest.mock import patch
        from run import validate_inputs

        with (
            tempfile.TemporaryDirectory() as tmp,
            patch("run.source", return_value="changed"),
        ):
            folder = Path(tmp) / "pad"
            folder.mkdir()
            (folder / "state.json").write_text("{}")
            with self.assertRaises(SystemExit):
                validate_inputs(folder, "original", None)
            self.assertFalse(folder.exists())
            self.assertTrue(next(Path(tmp).glob("invalid-pad-*/state.json")).exists())

    def test_manual_findings(self):
        from evidence import manual_findings
        from pathlib import Path
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "phone/123"
            folder.mkdir(parents=True)
            (folder / "run.log").write_text("start\nAUDIT-MANUAL|about en AX #9\n")
            self.assertEqual(
                manual_findings(folder.parent),
                [{"log": "phone/123/run.log", "line": 2, "issue": "about en AX #9"}],
            )

    NAMES = {
        "GITHUB_PERSONAL_ACCESS_TOKEN": False,
        "OPENAI_API_KEY": False,
        "Groq_ApiKey": False,
        "DART_KEY": False,
        "db_password": False,
        "AWS_SECRET_ACCESS_KEY": False,
        "GH_PAT": False,
        "PATH": True,
        "HEAVY_HELD": True,
        "KEYCHAIN_PATH": True,
        "PATTERN": True,
    }

    def test_credentials_are_scrubbed(self):
        from cleanenv import scrub

        env = dict.fromkeys(self.NAMES, "value")
        removed = scrub(env)
        self.assertEqual(set(env), {n for n, kept in self.NAMES.items() if kept})
        self.assertEqual(set(removed), {n for n, kept in self.NAMES.items() if not kept})

    def test_runner_drops_credentials_before_child_processes(self):
        import contextlib
        import io
        import os
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        import run

        seen = {}

        def record(command, **options):
            seen.update(os.environ)

        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.dict(
                os.environ,
                {
                    "HEAVY_HELD": "xcode",
                    "GITHUB_PERSONAL_ACCESS_TOKEN": "value",
                    "VERIFY_CANDIDATE": "",
                },
            ),
            patch("run.ROOT", Path(tmp)),
            patch("run.sp.run", side_effect=record),
            patch("sys.argv", ["run.py", "quick"]),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            run.main()
        self.assertEqual(seen["HEAVY_HELD"], "xcode")
        self.assertNotIn("GITHUB_PERSONAL_ACCESS_TOKEN", seen)

    def test_shell_scripts_drop_credentials_before_xcodebuild(self):
        import re
        import subprocess
        from pathlib import Path

        listed = subprocess.run(
            ["bash", "-c", "source ios/scripts/clean-env.sh; compgen -e"],
            env=dict.fromkeys(self.NAMES, "value") | {"PATH": "/usr/bin:/bin"},
            check=True,
            capture_output=True,
            text=True,
        ).stdout.split()
        for name, kept in self.NAMES.items():
            self.assertEqual(name in listed, kept, name)
        for script in Path("ios/scripts").glob("*.sh"):
            lines = script.read_text().splitlines()
            if any(re.match(r"(\w+=\S+ )*xcodebuild ", line) for line in lines):
                sourced = 'source "$root/ios/scripts/clean-env.sh"' in lines
                self.assertTrue(sourced, script.name)

    def test_evidence_key_covers_the_workflow_itself(self):
        import contextlib
        import subprocess
        import tempfile
        from pathlib import Path
        from run import source

        with tempfile.TemporaryDirectory() as tmp, contextlib.chdir(tmp):
            subprocess.run(["git", "init", "-q"], check=True)
            tracked = [
                "ios/App.swift",
                "contracts/vocabulary.json",
                "scripts/verification/run.py",
                "scripts/verification/evidence.py",
                "scripts/verification/workflow.py",
                "scripts/check.sh",
            ]
            for name in [*tracked, "backend/app.py"]:
                Path(name).parent.mkdir(parents=True, exist_ok=True)
                Path(name).write_text("original")
            original = source()
            Path("backend/app.py").write_text("changed")
            self.assertEqual(source(), original)
            for name in tracked:
                Path(name).write_text("changed")
                self.assertNotEqual(source(), original, name)
                Path(name).write_text("original")
            self.assertEqual(source(), original)

    def test_nightly_says_why_it_did_not_run(self):
        import contextlib
        import io
        from unittest.mock import patch
        import nightly

        with patch(
            "nightly.sp.check_output",
            side_effect=["feature\n", " M scripts/check.sh\n?? notes.md\n"],
        ):
            self.assertEqual(
                nightly.reasons(),
                [
                    "the branch is feature",
                    "2 changed or untracked: scripts/check.sh, notes.md",
                ],
            )
        with (
            patch("nightly.candidate", return_value=None),
            patch("nightly.reasons", return_value=["the branch is feature"]),
            patch("nightly.sp.run") as run,
            contextlib.redirect_stdout(io.StringIO()),
            self.assertRaises(SystemExit) as stopped,
        ):
            nightly.nightly()
        self.assertEqual(
            stopped.exception.code, "Not verified tonight: the branch is feature"
        )
        self.assertEqual(run.call_args.args[0][0], "osascript")
        self.assertEqual(run.call_args.args[0][-1], stopped.exception.code)

    def test_nightly_reports_a_failed_run(self):
        import contextlib
        import io
        import subprocess
        from unittest.mock import patch
        import nightly

        failed = subprocess.CompletedProcess([], 2)
        with (
            patch("nightly.candidate", return_value="abc"),
            patch("nightly.shutil.disk_usage") as disk,
            patch("nightly.sp.run", return_value=failed) as run,
            contextlib.redirect_stdout(io.StringIO()),
            self.assertRaises(SystemExit) as stopped,
        ):
            disk.return_value.free = 13 * 1024**3
            nightly.nightly()
        self.assertIn("Verification failed (exit 2)", stopped.exception.code)
        self.assertEqual(run.call_args.args[0][0], "osascript")

    def test_regression_names_paths_it_does_not_cover(self):
        import contextlib
        import io
        from unittest.mock import patch
        import run
        from scope import full_only

        paths = [
            "backend/app/ingest.py",
            "docs/verification.md",
            "ios/Footnote/Screens/WelcomeView.swift",
            "ios/Footnote/Components/Theme.swift",
            "ios/FootnoteKit/Sources/FootnoteKit/BundleStore.swift",
            "contracts/financial-vocabulary.json",
        ]
        self.assertEqual(full_only(paths), paths[3:])
        self.assertEqual(plan("regression", paths[:3]), plan("regression", paths))
        printed = io.StringIO()
        with (
            patch("run.changes", return_value=paths),
            patch("sys.argv", ["run.py", "regression"]),
            patch.dict("os.environ", {"HEAVY_HELD": ""}),
            contextlib.redirect_stdout(printed),
            self.assertRaises(SystemExit),
        ):
            run.main()
        self.assertIn("3 changed paths are outside the screen map", printed.getvalue())
        for name in paths[3:]:
            self.assertIn(name, printed.getvalue())
        self.assertNotIn("WelcomeView", printed.getvalue())

    def test_base_must_be_a_commit(self):
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        from run import changes

        with tempfile.TemporaryDirectory() as tmp:
            written = Path(tmp) / "diff.txt"
            for value in ["--output=" + str(written), "no-such-branch", "HEAD:Makefile"]:
                with (
                    patch.dict("os.environ", {"VERIFY_BASE": value}),
                    self.assertRaises(SystemExit) as stopped,
                ):
                    changes()
                self.assertIn("is not a commit", stopped.exception.code)
            self.assertFalse(written.exists())

    def test_base_diff_lists_the_changed_paths(self):
        import contextlib
        import subprocess
        import tempfile
        from pathlib import Path
        from unittest.mock import patch
        from run import changes

        git = ["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid"]
        with tempfile.TemporaryDirectory() as tmp, contextlib.chdir(tmp):
            subprocess.run(["git", "init", "-q"], check=True)
            Path("kept.txt").write_text("one")
            Path("edited.txt").write_text("one")
            subprocess.run([*git, "add", "kept.txt", "edited.txt"], check=True)
            subprocess.run([*git, "commit", "-q", "-m", "first"], check=True)
            Path("edited.txt").write_text("two")
            Path("new.txt").write_text("one")
            with patch.dict("os.environ", {"VERIFY_BASE": "HEAD"}):
                self.assertEqual(changes(), ["edited.txt", "new.txt"])

    def test_full_gate_fails_without_xcodegen(self):
        import shutil
        import subprocess
        import tempfile
        from pathlib import Path

        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "scripts").mkdir()
            shutil.copy("scripts/check.sh", Path(tmp) / "scripts/check.sh")
            gate = subprocess.run(
                ["/bin/bash", str(Path(tmp) / "scripts/check.sh")],
                env={"PATH": "/usr/bin:/bin"},
                capture_output=True,
                text=True,
            )
        self.assertNotEqual(gate.returncode, 0)
        self.assertEqual(gate.stdout.splitlines()[-1], "GATE: FAIL")
        self.assertIn("XcodeGen 2.49.0 is required", gate.stderr)
        self.assertNotIn("== lint", gate.stdout)

    def test_nightly_stops_when_the_installed_launcher_is_stale(self):
        import contextlib
        import io
        import tempfile
        from unittest.mock import patch
        import nightly

        with tempfile.TemporaryDirectory() as tmp:
            stale = Path(tmp) / "launcher.py"
            stale.write_text("# an older copy\n")
            with (
                patch("nightly.candidate", return_value="abc"),
                patch("nightly.__file__", str(stale)),
                patch("nightly.sp.run") as run,
                contextlib.redirect_stdout(io.StringIO()),
                self.assertRaises(SystemExit) as stopped,
            ):
                nightly.nightly()
        self.assertIn("installed launcher differs", stopped.exception.code)
        self.assertEqual(
            [call.args[0][0] for call in run.call_args_list], ["osascript"]
        )

    def test_simulator_scripts_restore_the_status_bar_on_failure(self):
        import shutil
        import subprocess
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name in ("walkthrough.sh", "screenshots.sh", "clean-env.sh"):
                (root / "ios/scripts").mkdir(parents=True, exist_ok=True)
                shutil.copy("ios/scripts/" + name, root / "ios/scripts" / name)
            (root / "ios/Footnote/Resources").mkdir(parents=True)
            (root / "ios/Footnote/Resources/footnote.sqlite").touch()
            tools = root / "tools"
            tools.mkdir()
            # simctl succeeds and is logged; xcodebuild fails after the override.
            (tools / "xcrun").write_text('#!/bin/bash\necho "$*" >> "$CALLS"\n')
            (tools / "xcodebuild").write_text("#!/bin/bash\nexit 70\n")
            for tool in tools.iterdir():
                tool.chmod(0o755)
            for command in (
                ["ios/scripts/walkthrough.sh", "UDID", str(root / "out.mp4")],
                ["ios/scripts/screenshots.sh", "UDID", "missing.app", str(root / "shots")],
            ):
                calls = root / "calls.log"
                calls.write_text("")
                done = subprocess.run(
                    ["/bin/bash", *command],
                    cwd=root,
                    env={"PATH": f"{tools}:/usr/bin:/bin", "CALLS": str(calls)},
                    capture_output=True,
                    text=True,
                )
                logged = calls.read_text().splitlines()
                self.assertNotEqual(done.returncode, 0, command[0])
                self.assertTrue(
                    any(c.startswith("simctl status_bar UDID override") for c in logged)
                )
                self.assertEqual(logged[-1], "simctl status_bar UDID clear", command[0])
