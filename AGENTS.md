# filing-footnote
Filing Footnote v0.1: neutral, figure-exact summaries of company filings. `PRODUCT.md` is product truth and outranks every other document. The code is still Filing Digest's backend and iPhone app until Footnote replaces it piece by piece.

Execution: LOCAL

## Layout
- `backend/`: Python 3.11 backend (`app/`, `db/init.sql`, `db/migrations/`, `tests/`)
- `ios/`: `Footnote.xcodeproj` (generated from `ios/project.yml`), `FootnoteKit` Swift package
- `contracts/`: `financial-vocabulary.json` shared by backend and Swift enums
- `docs/`: `DECISIONS.md`, `adr/`, `design/`, history; `CONTEXT.md`, `PRODUCT.md` at root

## Commands
- Setup: `.venv` (Python 3.11), `.venv/bin/pip install --require-hashes -r backend/requirements.lock` (includes Ruff)
- `make lint`, `make test`, `make test-db` (unique `*_test` DB), `make compose`
- `swift test --package-path ios/FootnoteKit`
- iOS build/test and xcodegen details: `docs/agent-notes.md`

## Verify
Read [docs/verification.md](docs/verification.md). Run `make verify-quick` during edits.
Use `make verify-plan` then `make verify-changes` for the branch and working tree.
For a local UI iteration use `make verify-focused VERIFY_FILES=ios/Footnote/Screens/WelcomeView.swift` with the actual paths.
Run `make verify-regression` before a UI merge. Keep `make verify-full` for release candidates,
shared changes, redesigns, toolchain upgrades and overnight verification. Report scope,
timings, skips, failures and visual review separately. Never promote a baseline automatically.
Rerun the same command to resume. Never substitute focused results for a full pass.
`scripts/check.sh` (host gate including the XcodeGen check) and `scripts/check.sh --fast` (host gate without XcodeGen); ends with `GATE: PASS`.
Xcode builds/tests and simulator boots via `~/.agents/bin/heavy xcode -- <cmd>`; one simulator at a time; never the user's own simulators.

## Gotchas
- Generated prose uses digits only in source-backed labels permitted by [D111](docs/DECISIONS.md#d111--neutrality-guard-labels-report-type-endings-legal-%EB%A7%A4%EC%88%98%EB%A7%A4%EB%8F%84--2026-11-28) and D112. Figures come from structured data and use exact decimals (keep `Decimal` in Financial Facts).
- Be neutral: no hype or judgement words, no predictions, no advice. State what the filing says and attribute it to the company.
- Only summaries the owner approved ship.
- `filing-agent` and `filing-digest` are read-only partner repos; change nothing there. Pinned links in `docs/agent-notes.md`.
- Never commit or print `backend/.env`. Never add a `LICENSE` file or license field.
- Record significant decisions in `docs/DECISIONS.md` and `docs/adr/`; old entries are never edited. Docs dated before 2026-11-17 describe Filing Digest and are history.
- Never point destructive persistence tests at the local corpus or the owner's Homebrew PostgreSQL; use the Compose database on 5433.
- `backend/db/init.sql` stays aligned with `backend/app/db/models.py`; existing DBs change only via `backend/db/migrations/` SQL.
- Backend metric vocabulary and Swift enums match `contracts/financial-vocabulary.json`.
- DART XML uses `defusedxml`; keep `crtfc_key` redaction in `logging_config.py`.
- antislop: apply the `antislop` skill (`~/.agents/skills/antislop/SKILL.md`) for product copy, code comments and UI; mode DURING. Read `docs/design/DESIGN.md` before UI work.
- `.memory/` is private and git-ignored: read `.memory/README.md` at session start; update `.memory/handoff.md` before ending a session that changed something. Owner preferences about agent work go in `.memory/decisions.md`.

## Docs
- `docs/agent-notes.md`, `docs/DEVELOPMENT.md`, `docs/ARCHITECTURE.md`, `docs/DECISIONS.md`, `CONTEXT.md`
