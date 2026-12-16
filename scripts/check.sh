#!/usr/bin/env bash
# Runs the repo's lint and offline test targets and ends with GATE: PASS or GATE: FAIL.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
FAST=""
case "${1-}" in
  --fast) FAST=1 ;;
  "") ;;
  *) echo "Usage: $0 [--fast]" >&2; exit 2 ;;
esac
PYTHON="${PYTHON:-.venv/bin/python}"
case "$PYTHON" in /*) ;; *) PYTHON="$ROOT/$PYTHON" ;; esac
RUFF="${RUFF:-$(dirname "$PYTHON")/ruff}"

STEP="start"
SKIPPED=""
finish() {
  status=$?
  if [ "$status" -eq 0 ]; then
    [ -z "$SKIPPED" ] || echo "skipped: $SKIPPED"
    echo "GATE: PASS"
  else
    echo "step failed: $STEP" >&2
    echo "GATE: FAIL"
  fi
}
trap finish EXIT

run() {
  STEP="$1"
  shift
  echo "== $STEP"
  "$@"
}

skip() {
  echo "== skipped: $1"
  SKIPPED="${SKIPPED:+$SKIPPED; }$1"
}

# ios/Footnote.xcodeproj is generated from ios/project.yml and committed. Another XcodeGen
# version writes a different file, so the version is pinned. The full gate stops here when
# XcodeGen is missing, before the long steps; --fast is the way to run without it.
XCODEGEN_VERSION="2.49.0"
local_bin="$ROOT/.local/tooling/xcodegen-$XCODEGEN_VERSION/bin"
if [ -x "$local_bin/xcodegen" ]; then
  export PATH="$local_bin:$PATH"
fi
if [ -z "$FAST" ] && ! command -v xcodegen >/dev/null 2>&1; then
  STEP="XcodeGen $XCODEGEN_VERSION is required (scripts/check.sh --fast skips the project check)"
  exit 1
fi

run "lint" make lint PYTHON="$PYTHON" RUFF="$RUFF"
run "offline tests" make test PYTHON="$PYTHON"
# FootnoteKit runs on the host Mac with swift test (no simulator); other hosts skip it.
if [ "$(uname -s)" = "Darwin" ]; then
  run "FootnoteKit tests" swift test --package-path ios/FootnoteKit
else
  skip "FootnoteKit tests (swift test needs macOS)"
fi

# The verification workflow has its own unit tests. One of them compiles the screenshot
# comparison with swiftc, so they run on macOS only.
run "verification workflow lint" "$RUFF" check scripts/verification
if [ "$(uname -s)" = "Darwin" ]; then
  run "verification workflow tests" "$PYTHON" -m unittest discover -s scripts/verification
else
  skip "verification workflow tests (swiftc needs macOS)"
fi

# Regenerate the Xcode project and compare. On drift, or when generation itself fails,
# restore the checked-in copy and fail.
xcodeproj_current() {
  found="$(xcodegen --version 2>/dev/null | sed -n 's/^Version: //p')"
  if [ "$found" != "$XCODEGEN_VERSION" ]; then
    echo "the Xcode project check expects XcodeGen $XCODEGEN_VERSION, found ${found:-no version}" >&2
    return 1
  fi
  (
    snapshot="$(mktemp -d)"
    restore() {
      status=$?
      if [ "$status" -ne 0 ]; then
        rm -rf ios/Footnote.xcodeproj
        cp -R "$snapshot/Footnote.xcodeproj" ios/
      fi
      rm -rf "$snapshot"
      exit "$status"
    }
    trap restore EXIT
    cp -R ios/Footnote.xcodeproj "$snapshot/"
    xcodegen generate --quiet --spec ios/project.yml
    if ! diff -r "$snapshot/Footnote.xcodeproj" ios/Footnote.xcodeproj >"$snapshot/drift.diff"; then
      echo "ios/Footnote.xcodeproj is stale: run xcodegen generate --spec ios/project.yml" >&2
      echo "committed (<) against regenerated (>), first 60 lines:" >&2
      head -n 60 "$snapshot/drift.diff" >&2
      exit 1
    fi
  )
}
if [ -n "$FAST" ]; then
  skip "Xcode project check (--fast)"
else
  run "Xcode project matches project.yml" xcodeproj_current
fi

# Companies are compared by growth rates and margins only; the app never converts one
# currency into another (D84). Fail when app code names an exchange rate or a conversion.
# The pattern matches the one in FootnoteKit's FigureCompareTests. grep exits 1 when nothing
# matches; a match (0) or a grep error (2) fails the step. macOS grep exits 1 for a missing
# folder, so the folders are checked first.
no_currency_conversion() {
  for dir in ios/Footnote ios/FootnoteKit/Sources; do
    if [ ! -d "$dir" ]; then
      echo "the currency conversion grep has no $dir to search" >&2
      return 1
    fi
  done
  status=0
  grep -rnEi 'exchange_?rate|fx_?rate|conversion_?rate|convert(ed)?_?(currency|amount)|currency_?conver|usd_?(to|per)_?krw|krw_?(to|per)_?usd|\bfx\b' \
    --include='*.swift' ios/Footnote ios/FootnoteKit/Sources || status=$?
  case "$status" in
    1) return 0 ;;
    0) echo "app code names a currency conversion" >&2 ;;
    *) echo "the currency conversion grep failed (exit $status)" >&2 ;;
  esac
  return 1
}
run "no currency conversion in the app" no_currency_conversion
# Contract tests are added here.
