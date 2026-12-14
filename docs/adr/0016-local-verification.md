# ADR 0016 · Local verification by change scope

Accepted 2026-12-14, D140.

The same iPhone and iPad release audit was being repeated while individual
screens were still changing. The owner reported 20–24 hours or more per pass.
We do not have a measured equivalent historical run for a speed comparison.

Use fast host checks while editing, select related UI tests for local changes,
run core journeys on both devices before merging UI changes and keep all
XCTest methods and all six accessibility configurations for the full pass.
Unknown paths and shared code default to full coverage in automatic selection.
Pin the clean local main commit overnight, keep one checkout and serialize Xcode work.

A screen checkpoint is reusable only in its plan, device, Xcode, runtime and
input context. Changes to shared app code or tests invalidate the UI run.
A missing checkpoint or screenshot returns the configuration to the queue.
The original result bundles remain available after retries. Visual approval
is separate from automated test results. See [the runbook](../verification.md).
