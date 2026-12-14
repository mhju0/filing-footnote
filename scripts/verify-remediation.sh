#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ ${1:-} == --full ]] || exit 2
base="$PWD/.memory/remediation"
[[ -s "$base/baseline.sha256" ]] || { echo "Missing December audit manifest" >&2; exit 1; }
unset TESTS PYTEST_ADDOPTS TEST_DATABASE_URL TEST_DATABASE_ADMIN_URL FOOTNOTE_BUNDLE
unset FOOTNOTE_AUDIT_ONLY TEST_RUNNER_FOOTNOTE_AUDIT_ONLY
run=$(mktemp -d "$base/run.XXXXXXXX")
exec > >(tee "$run/full.log") 2>&1
echo "Evidence directory $run"
head=$(git rev-parse HEAD)
echo "$head" > "$run/head"
test -z "$(git status --porcelain)"
shasum -a 256 --quiet -c "$base/baseline.sha256"
export PATH="$PWD/.memory/audit/xcodegen/bin:$PATH"
xcodegen --version | grep -F '2.49.0'
scripts/check.sh
bash scripts/remediation-db.sh "$run"
bash scripts/remediation-reader.sh "$run"
test "$(git rev-parse HEAD)" = "$head"
test -z "$(git status --porcelain)"
shasum -a 256 --quiet -c "$base/baseline.sha256"
echo 'REMEDIATION: PASS'
