PYTHON ?= $(CURDIR)/.venv/bin/python
RUFF ?= $(CURDIR)/.venv/bin/ruff

.PHONY: check lint test test-db compose data data-preview faithfulness faithfulness-eval

check: lint test compose

lint:
	cd backend && "$(RUFF)" check .

# Target individual tests with: make test TESTS='tests/test_comparison_cases.py -k margin'
test:
	cd backend && env -u DART_API_KEY -u TEST_DATABASE_URL "$(PYTHON)" -m pytest -q $(TESTS)

test-db:
	cd backend && "$(PYTHON)" -m tests.run_postgres

compose:
	docker compose config -q

# Bundled SQLite file and report in dist/ (git-ignored). Release build by default; add
# DATA_FLAGS=--allow-unapproved for a development build. PINNED is the directory of pinned
# regulator responses; DATABASE_URL picks the build database.
data:
	$(if $(AS_OF),,$(error set AS_OF=YYYY-MM-DD))
	$(if $(PINNED),,$(error set PINNED=<directory of pinned regulator responses>))
	cd backend && "$(PYTHON)" -m app.build.export --as-of "$(AS_OF)" \
		--out "$(CURDIR)/dist/footnote.sqlite" --pinned "$(abspath $(PINNED))" $(DATA_FLAGS)

# The same bundle as a preview for internal TestFlight (D90): filings without approved
# summaries are left out and listed in the report; every other release check stays on.
data-preview:
	$(if $(AS_OF),,$(error set AS_OF=YYYY-MM-DD))
	$(if $(PINNED),,$(error set PINNED=<directory of pinned regulator responses>))
	cd backend && "$(PYTHON)" -m app.build.export --as-of "$(AS_OF)" --preview \
		--out "$(CURDIR)/dist/footnote.sqlite" --pinned "$(abspath $(PINNED))"
	cd backend && "$(PYTHON)" -m app.build.verify "$(CURDIR)/dist/footnote.sqlite" --preview \
		--pinned "$(abspath $(PINNED))"

# Faithfulness report for every staged and approved summary line (D97); verify --release reads
# it. AS_OF is the summary run's --as-of; DATABASE_URL picks the build database.
faithfulness:
	$(if $(AS_OF),,$(error set AS_OF=YYYY-MM-DD))
	cd backend && "$(PYTHON)" -m app.build.faithfulness check --as-of "$(AS_OF)" --list

# Scores the check on the labelled lines in backend/tests/fixtures/faithfulness (offline).
faithfulness-eval:
	cd backend && "$(PYTHON)" -m app.build.faithfulness eval

VERIFY = $(PYTHON) scripts/verification/run.py
.PHONY: verify-workflow verify-quick verify-changes verify-focused verify-regression verify-full verify-plan
verify-workflow:
	$(RUFF) check scripts/verification
	~/.agents/bin/heavy xcode -- $(PYTHON) -m unittest discover -s scripts/verification -v
verify-quick verify-changes verify-focused verify-regression verify-full:
	~/.agents/bin/heavy xcode -- $(VERIFY) $(@:verify-%=%)
verify-plan:
	$(VERIFY) changes --plan

.PHONY: verify-nightly-install verify-nightly-remove verify-nightly
verify-nightly-install verify-nightly-remove:
	$(PYTHON) scripts/verification/nightly.py $(@:verify-nightly-%=%)
verify-nightly:
	$(PYTHON) scripts/verification/nightly.py run
