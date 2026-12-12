#!/usr/bin/env bash
set -euo pipefail
run=$1
project="footnotecheck$(uuidgen | tr -d - | tr A-Z a-z)"
export POSTGRES_USER=filing_footnote POSTGRES_DB=filing_footnote POSTGRES_PASSWORD=filing_footnote_dev
export TEST_DATABASE_ADMIN_URL="postgresql://$POSTGRES_USER:$POSTGRES_PASSWORD@127.0.0.1:5433/postgres"
unset TEST_DATABASE_URL DATABASE_URL
test -z "$(docker compose -p "$project" ps -aq)"
trap 'docker compose -p "$project" down -v' EXIT
docker compose -p "$project" up -d --wait db
docker compose -p "$project" port db 5432 | grep -Fx '127.0.0.1:5433'
mkdir "$run/coverage"
echo 'import coverage; coverage.process_startup()' > "$run/coverage/sitecustomize.py"
export PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$run/coverage:$PWD/.memory/audit/tools"
export COVERAGE_FILE="$run/coverage/.coverage"
export COVERAGE_PROCESS_START="$run/coverage.ini"
printf '[run]\nbranch = True\nparallel = True\nsource = %s/backend/app\ndata_file = %s\n' "$PWD" "$COVERAGE_FILE" > "$COVERAGE_PROCESS_START"
make test > "$run/offline.log" 2>&1
make test-db > "$run/db.log" 2>&1
grep -E '[0-9]+ passed, 51 skipped' "$run/offline.log"
awk '/ passed in /{total+=$1} END{print total, "database tests passed"; exit (total < 45)}' "$run/db.log"
unset COVERAGE_PROCESS_START
.venv/bin/python -m coverage combine "$run/coverage"
.venv/bin/python -m coverage json -o "$run/python.json"
