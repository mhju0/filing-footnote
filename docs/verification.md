# Local verification

Run from the repository root with the project Python 3.11 environment, Xcode 27,
the iOS 27.2 runtime, XcodeGen 2.49.0 and the shared heavy wrapper. The full gate
requires this XcodeGen version on PATH or in `.local/tooling/xcodegen-2.49.0/bin`.
No script pins Xcode: each report records the version it ran on, and CI's App
workflow uses 27.2.
The device jobs use a temporary iPhone 17 Pro followed by an iPad Pro 11-inch
(M5). They build the simulator test binaries once and use the same build for
both devices. The app uses its Debug data fallback and the audits use their
own fixtures. These runs do not verify release data or physical devices.
Both status bars are fixed at 9:41, and the iPad date at Sun Jan 9, so pictures from
different days can be compared.

| When | Command | Coverage |
|---|---|---|
| Editing | `make verify-quick` | Ruff, backend offline suite, FootnoteKit and currency guard |
| Inspect selection | `make verify-plan` | Prints changed files, both device plans, screen names and test methods without launching Xcode |
| Verify a change | `make verify-changes` | Quick plus the scope selected from Git |
| Iterate on one file | `make verify-focused VERIFY_FILES=ios/Footnote/Screens/WelcomeView.swift` | Direct screens and related flow, Korean default on iPhone and English large text on iPad |
| UI merge | `make verify-regression` | Core journeys, VoiceOver, split view, six configurations for mine, company, welcome and mapped changed screens |
| Release, redesign or shared change | `make verify-full` | Host gate with project check, all UI methods and every registered audit screen |
| Edit this workflow | `make verify-workflow` | Selection, result parsing, evidence and scheduling checks |

Automatic selection uses the merge base with local origin/main, including
staged, unstaged and untracked files. Refresh the remote ref before a branch
review. Set `VERIFY_BASE=HEAD` to isolate working changes. Quote multiple
space-separated paths for `VERIFY_FILES`. This override only affects focused
runs. Check the plan before relying on a narrow scope. A shared component,
unknown path, fixture, navigation or contract change selects full UI coverage.
A regression run is the exception: it keeps its fixed scope and prints the
changed paths that only `make verify-full` covers.
Backend-only and documentation-only changes use the host gate. For database
or export changes run the relevant database checks separately against the
isolated Compose test database. The App workflow builds the Mac app
and runs its unit tests on pull requests that change `ios/`, `contracts/` or the workflow.
It is not a required check (D116).

## Evidence and recovery

Use the printed directory under `build/verification/<level>/`. The JSON report
lists input identity, environment, planned methods, test results, wall times,
screen and audit timings. Check each device's numbered attempt for `run.log`
and `tests.xcresult`. Only the opt-in video script and the phone's two
iPad-specific tests may skip. Recording mode is disabled.

Repeat the same command after an interruption or failure. Passing XCTest
methods and completed screen configurations are reused for matching inputs.
A missing screenshot returns the screen to the queue. Interrupted methods
without an XCTest result run again. All earlier attempts remain in the
report. Use `VERIFY_FRESH=1 make verify-full` for a separate clean run. Repeat with the flag to resume an incomplete fresh pass.
Do not edit source during a foreground run. An overnight run defers when the checkout is dirty or on a feature branch. Timings on a resumed run measure remaining work.

Open `review.md` in a Markdown viewer. Review new, missing, resized and
changed images, including scrolled views and large text. Inspect spacing,
contrast, touch targets, truncation, language and split-view navigation.
The diff highlights changed pixels in pink. A passing test report does not
approve the visuals. Without an approved reference every image needs review.
Only after explicit owner approval, copy a passing full report.json and both
device shots directories into `build/verification/approved/`, preserving
`phone/shots` and `pad/shots`. Keep the previous reference for rollback.
Do not point this folder at mutable run output.

## Overnight verification

`make verify-nightly-install` registers the local macOS LaunchAgent at 00:30
local time. `make verify-nightly-remove` unregisters it. `make verify-nightly`
runs the same job immediately. The Mac must be logged in and awake for an
on-time start. The installer copies the launcher to `build/verification/launcher.py`.
Reinstall after removing the build folder or changing the launcher.

The job starts only on clean local main; an untracked file counts as a change.
When it does not start, or the run fails, it writes the branch and the changed
paths to the log, shows a macOS notification and exits non-zero. It never
switches branches or creates a worktree. It checks the commit again after obtaining the Xcode
slot, before each device and at completion. Builds and results live under
`build/verification/`. Matching evidence is reused after the host checks.
See `build/verification/nightly.log` and `build/verification/full/`.
There is no automatic release or screenshot approval. Keep at least 12 GiB
available and archive old evidence outside the checkout as needed.
