# Filing Footnote

Footnote is an iPhone, iPad and Mac app that explains, in plain Korean and English, what 18 Korean and US companies have filed with their regulators, DART in Korea and the SEC in the US. For each company it covers the latest annual report and up to ten recent event filings: results, dividends, buybacks, executive changes, company outlooks and similar. Each filing gets a three-line summary attributed to the company, the figures it states, and a link to the original.

### Why not a chatbot or a brokerage summary?

Brokerage apps and AI assistants also summarise filings. Footnote's summaries are built on three rules:

- No figure passes through a model. Figures come from the regulator's structured data (SEC XBRL, DART's financial statements and the filing's own tables) and are stored as exact decimals. Footnote keeps this split from Filing Agent, whose 2026-09-07 benchmark had two local models give −14.38% and −14.45% for Samsung Electronics' FY2023 revenue change of −14.33% ([case study](docs/CASE_STUDY.md#what-footnote-dropped-from-the-earlier-projects)).
- Each summary line opens to the sentence in the filing it was written from ([D101]).
- Nothing ships until the owner approves it, filing by filing, in both languages. Each approval is bound to a hash of the exact approved lines and of the filing text, the prompt version, the model and the word-list version, so a change to any of them voids the approval and a release refuses the summary.

The app runs offline from a bundled read-only database. It gives no investment advice and makes no predictions. If asked "Should I buy this?", the app says it does not tell anyone to buy or sell, and points to its questions about the fundamentals, profit and the recent trend.

**Status:** a personal project, not on the App Store. An App Store release is being explored ([D136](docs/DECISIONS.md#d136--explore-an-app-store-release--2026-12-07-proposed)), not planned. Version 1.0.0 is installed only on the owner's own devices. Its bundled December 5, 2026 edition covers 18 companies.

Follow a company to read its event filings in News. Search accepts a company and a subject such as
`삼성전자 배당`, a ticker and form such as `AAPL 10-K`, or a receipt number. Each filing's source
section can share a citation with its date, regulator identifier and official link.
An About screen, opened from the end of the glossary, from the note under every summary and from the Mac app menu, explains how a summary is made, where the data comes from and which refusal reasons the app can give ([D130]).

## Screenshots

Taken on 2026-11-30 in the iPhone simulator, from a preview bundle: real filings, with only the summaries the owner has approved.

<table>
<tr>
<td width="33%"><img src="docs/screenshots/iphone-results-ko-20261130.png" alt="Hyundai Motor's preliminary results filing in Korean. Revenue, operating income, net income and net income attributable to owners for July to September 2026, each with the same quarter a year earlier and the percentage change."></td>
<td width="33%"><img src="docs/screenshots/iphone-results-en-20261130.png" alt="The same preliminary results filing in English."></td>
<td width="33%"><img src="docs/screenshots/iphone-questions-ko-20261130.png" alt="Hyundai Motor's company page in Korean with six fixed questions to ask about the company, followed by its periodic reports."></td>
</tr>
<tr>
<td>Filing figures against the same quarter last year, Korean</td>
<td>The same filing in English</td>
<td>Fixed questions on a company page</td>
</tr>
<tr>
<td><img src="docs/screenshots/iphone-company-summary-ko-20261203.png" alt="Hyundai Motor's company page in Korean: 2025 consolidated revenue of 186조 2,545억원, up 6.29% from the year before, and the July to September 2026 quarter's revenue, operating income and net income attributable to owners against the same quarter a year earlier."></td>
<td><img src="docs/screenshots/iphone-company-summary-en-20261203.png" alt="The same company page in English: FY2025 revenue of ₩186.25 trillion, up 6.29%, and the latest quarter with revenue down 3.45%, operating income up 5.52% and net income attributable to owners down 24.63%."></td>
<td><img src="docs/screenshots/iphone-glossary-ko-20261203.png" alt="The Korean glossary with a search field, a group of frequently seen terms such as revenue, operating income, net income, EPS and operating margin, and an index along the right edge."></td>
</tr>
<tr>
<td>Company page, Korean</td>
<td>Company page, English</td>
<td>Glossary, Korean</td>
</tr>
</table>

The second row was taken on 2026-12-03 at commit f664d2b in the iPhone simulator, from a preview bundle with filings up to 2026-11-19.

<img src="docs/screenshots/mac-filing-summary-ko-dark-20261203.png" alt="The Mac app in Korean, dark mode: the company list on the left, Samsung Electronics' company page in the middle, and on the right its August 21, 2026 share buyback decision with the filing's figures (shares, amount, period, board date) and three approved summary lines." width="720">

The Mac app on 2026-12-03, from the same bundle. That bundle predates source sentences, so they are not shown here; the earlier Mac capture below shows them.

Earlier captures from 2026-11-26, taken before the first-run guide went to two pages ([D128]) and before a source sentence opened from the summary line itself ([D129]): [company page, Korean](docs/screenshots/iphone-company-summary-ko.png), [company page, English](docs/screenshots/iphone-company-summary-en.png), [glossary](docs/screenshots/iphone-glossary-ko.png) and the [Mac app](docs/screenshots/mac-filing-source-sentences-ko-dark.png).

Older screens (2026-11-20, development bundle) are in [docs/screenshots/footnote/](docs/screenshots/footnote/). A [walkthrough video](https://github.com/mhju0/filing-footnote/releases/tag/walkthrough-2026-11-20) (2&nbsp;min&nbsp;23&nbsp;s) was recorded on 2026-11-20, before the summary card, source sentences and first-run guide were&nbsp;added.

## Architecture

```
DART / SEC APIs
  └─ ingest ─────────────── PostgreSQL build database + pinned raw responses
       └─ summaries ─────── Groq (free tier) or a fixed template, then the neutrality guard
            └─ faithfulness ─ each line aligned to its source sentences
                 └─ review + approve ── the owner reads and approves every summary
                      └─ export + verify ── footnote.sqlite (read-only, exact decimals)
                           └─ FootnoteKit ── SwiftUI app on iPhone, iPad and Mac
```

Everything above the app runs on the owner's Mac before a build. The app itself makes no network call to show a filing; only the "open the original" link needs the internet.

- **Ingest** (`backend/app/ingest`, `backend/app/clients`). Fetches annual reports, financial statements and twelve months of event filings from DART and SEC EDGAR. Each filing gets one category from fixed rules, not from a model ([ADR 0004](docs/adr/0004-event-filings-in-scope.md), [ADR 0007](docs/adr/0007-notices-and-wider-event-scope.md)). With `--save-pinned` it keeps the regulator's raw responses, and the export later re-parses every figure from them and fails on any difference.
- **Summaries** (`backend/app/build/summaries.py`). One model call writes the Korean and English lines together. Filings that are tables (preliminary results, dividends, unit sales, outlooks) get template lines with the table's values and no model call ([D78]).
- **Owner approval** (`app.build.review`, `app.build.approve`). The review page shows each line with its faithfulness verdict and source sentence, flagged summaries first. Only rows the owner approves move to the tracked `backend/data/summaries/approved.jsonl`. Agents and the model reviewer never approve.
- **Bundle** (`app.build.export`, `app.build.verify`). A STRICT SQLite file, schema 5, with figures stored as canonical decimal strings ([ADR 0006](docs/adr/0006-bundled-sqlite-with-exact-decimals.md)) and a `summary_sources` table holding each line's source sentences (D101). A release export refuses unapproved or stale summaries, unapproved glossary wording, figures that differ from the pinned source, and lines that fail the faithfulness gate. A release build of the app refuses a&nbsp;development&nbsp;bundle.
- **App** (`ios/`). One SwiftUI target for iPhone, iPad and native Mac, not Catalyst ([ADR 0008](docs/adr/0008-native-multiplatform-app.md)). The FootnoteKit Swift package reads the bundle and holds the models, formatting and comparison calculator, so it is tested with `swift test` without a simulator. The comparison rules are a shared contract: Python and Swift both pass the same 112 cases in `contracts/comparison-cases.json`. Cross-company comparisons use growth rates and margins only, and the gate fails if app code converts a currency ([D84]).
- **Ask about this company** ([D99]). Six fixed questions on the company page, answered by FootnoteKit from the bundle with fixed sentences and exact figures. On iPad and Mac, Apple's on-device model sorts a typed question into one of the six questions, or into none; it generates no text the user sees ([D108]).

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) has the modules and the bundle contract.

## How the model is used

Generation runs on Groq's free tier with `qwen/qwen3.8-27b` ([D68]), and summaries stay on the free tier ([D88]). The free tier set several limits in the code: at most 768 output tokens per summary call, DART source text cut at 7,000 characters to stay under the per-minute input limit ([D69]), a wait between calls, and one retry after an HTTP 429. Output that never becomes valid JSON skips the section instead of stopping the run ([D71]).

Each generated line then goes through three checks.

1. **Neutrality guard** (`backend/app/llm/neutrality_guard.py`, word lists in [contracts/neutrality-lexicon.json](contracts/neutrality-lexicon.json)). Rules N1 to N8: no amounts, counts, percentages or durations (figures come from structured data; a digit may appear only in a year, quarter, round, plant or form name that the filing itself uses, [D111], [D112]), no evaluative words, no prediction beyond the filing, attribution to the company, an official source link, line count and length, no advice, and the right language. A failing summary is retried once with the violations listed, then withheld. N9 flags soft intensity words as a warning only ([ADR 0005](docs/adr/0005-neutrality-guards.md)).
2. **Model reviewer**. One advisory call per summary that passed the guard. It stores flags for the owner and never approves or blocks.
3. **Faithfulness aligner** (`backend/app/build/faithfulness.py`, [D97], [D102], [D103]). The guard checks how a line is written, not whether the filing says it. In a pilot, a line replaced the region named in a filing with a different place, and neither the guard nor the reviewer caught it. The aligner is deterministic and makes no model call. It cuts the source text into sentences, matches Korean words by stem and English words by prefix, treats places, products, currencies, numbers and acronyms as strict entities ([contracts/faithfulness-lexicon.json](contracts/faithfulness-lexicon.json)), and scores each line against its best span of up to two sentences. Overlap from 0.7 is `supported`, from 0.4 `partly`, below that `unsupported`. A strict entity the source never names, or a rival action (acquire instead of dispose, appoint instead of resign), makes a line `unsupported`.

**Release gate.** `verify --release` blocks any `unsupported` line by default, unless the owner has read it and recorded an override that is bound to the line's hash, so an edit voids it. `partly` lines show on the review page but do not block. Over the approved summaries the gate counts 0 unsupported lines; the owner accepted 2: line 3 of one SEC filing in both languages, a faithful paraphrase of a list of note tranches ([D100], [D105]).

**Eval.** `make faithfulness-eval` scores the aligner on 73 labelled lines from 22 cases in both languages: real approved lines and synthetic edits of them (a swapped region, product, action, number or negation). The labels were written by the coding agent and have not been reviewed by the owner.

| Aligner `f3-2026-11-26` | Precision | Recall |
|---|---|---|
| `unsupported`, all 73 lines | 14 / 14 | 14 / 24 |
| `unsupported`, held-out test split (39 lines) | 4 / 4 | 4 / 9 |
| `partly` or `unsupported`, all 73 lines | 20 / 26 | 20 / 28 |

It has not falsely blocked a faithful line, and it misses many unfaithful ones. It misses a changed word that the same filing uses elsewhere, a name the lexicon does not hold, and a Korean-only edit whose English twin is faithful. A flipped negation lands on `partly`, which does not block. The test split's real lines come from rows the lexicon was tuned on, so only its synthetic edits are unseen. This is why a person still approves every summary.

## Accessibility

- **VoiceOver and Apple's audit.** `AccessibilityAuditUITests` runs `performAccessibilityAudit` on 30 screens in Korean and English, at the default text size, at Accessibility XL and in dark mode: six configurations, each checking contrast, element detection, hit regions, element descriptions, Dynamic Type, clipped text and traits. Long screens are audited again after each swipe. Source sentences are tagged with the filing's language so VoiceOver reads them in that voice, and ▲ and ▼ are read as "increased" and "decreased".
- **Dynamic Type.** All 30 audited screens are also checked at Accessibility XL. Figures never break inside a number, and a word wider than the line shrinks instead of breaking ([D87], [D98]).
- **Korean line breaks.** SwiftUI has no `word-break: keep-all`, so app text goes through `Text(words:)` in `KeepAll.swift`, which puts a word joiner between the letters of each Korean word. Korean therefore wraps only between words ([D80]). In the first-run guide, one-letter words are also bound to the next word, so no line ends on one.
- **Reduce Motion.** The few animations (rolling digits, expanding rows) are off when Reduce Motion is on ([D106]).

## Run it

### The gate

Requires Python 3.11. On macOS it also runs the FootnoteKit tests with Xcode's `swift test`. The full gate needs XcodeGen&nbsp;2.49.0, and `scripts/check.sh --fast` runs without it and skips the project check.

```bash
python3.11 -m venv .venv
.venv/bin/pip install --require-hashes -r backend/requirements.lock
scripts/check.sh
```

The last line must be `GATE: PASS`. It runs Ruff, the offline backend tests, the FootnoteKit tests, a check that `ios/Footnote.xcodeproj` matches `ios/project.yml`, and a check that no app code converts currencies. It needs no database, API key or network.

### The backend

Building a data bundle needs a DART API key, an SEC contact string and a Groq API key in `backend/.env` (git-ignored), plus the Compose PostgreSQL (`docker compose up -d db`, port 5433). From `backend/`:

```bash
../.venv/bin/python -m app.ingest --source dart --ticker 005930 --save-pinned data/pinned
../.venv/bin/python -m app.ingest events --source dart --ticker 005930 --save-pinned data/pinned
../.venv/bin/python -m app.build.summaries generate --as-of 2026-11-19
../.venv/bin/python -m app.build.review --out ../dist/review.html
```

Then, from the repository root, `make faithfulness AS_OF=2026-11-19` and `make data AS_OF=2026-11-19 PINNED=backend/data/pinned` (or `make data-preview` with the same arguments). [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) has&nbsp;every&nbsp;step.

### The app

The Xcode project is generated from `ios/project.yml` and committed, so a fresh checkout opens as is. Without a bundle at `ios/Footnote/Resources/footnote.sqlite` (git-ignored), a debug build falls back to the small FootnoteKit test fixture, so the app also runs from a clean checkout.

```bash
xcodebuild test -project ios/Footnote.xcodeproj -scheme Footnote \
  -destination 'platform=iOS Simulator,id=<UDID>' CODE_SIGNING_ALLOWED=NO
xcodebuild test -project ios/Footnote.xcodeproj -scheme Footnote \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
xcodebuild test -project ios/Footnote.xcodeproj -scheme FootnoteUITests \
  -destination 'platform=iOS Simulator,id=<UDID>' CODE_SIGNING_ALLOWED=NO
```

Run the accessibility audits on a freshly booted simulator; a long run on one simulator slows later audits ([D107]).

## Current numbers

Measured on 2026-12-03 at commit `f664d2b` (`main`), unless a row says it was measured at `f71cf30` on 2026-11-29.

| Number | Value | Source |
|---|---|---|
| Companies | 18 (9 DART, 9 SEC) | PRODUCT.md |
| Events&nbsp;per&nbsp;company | up to 10 | `EVENT_CAP` in `backend/app/build/export.py` ([D76]) |
| Approved&nbsp;summaries | 256 Korean–English pairs over 216 filings: 204 written by the model, 30 from templates, 22 reviewed event summaries pinned to review receipts (model field `codex`); 1,464&nbsp;lines. Counted on 2026-12-05 at `35db385` | `backend/data/summaries/approved.jsonl`; `reviewed-event-receipts.json` |
| Approved&nbsp;lines&nbsp;with&nbsp;a&nbsp;digit | 7, each a year, round or form name the filing uses | `approved.jsonl`; D111 |
| Left&nbsp;out&nbsp;by&nbsp;the&nbsp;owner | 6 event filings; 5 sections of 4 annual reports, whose filings and figures still ship | `excluded_filings.jsonl` ([D109], [D113]); `excluded_sections.jsonl` ([D114]) |
| Unsupported&nbsp;lines | 0 at the release gate; the&nbsp;owner&nbsp;accepted&nbsp;2 | D105, D114; `backend/data/summaries/faithfulness_accepted.jsonl`. Measured at `f71cf30` on 2026-11-29; the release export was not re-run |
| Faithfulness&nbsp;eval | see the table above; rerun on 2026-12-03 with the same numbers | `make faithfulness-eval` |
| Backend&nbsp;offline&nbsp;tests | 1,954 passed, 57&nbsp;skipped | `scripts/check.sh` (`make test`) |
| FootnoteKit&nbsp;tests | 203 tests in 27 suites, all passed | `scripts/check.sh` (`swift test`) |
| App&nbsp;unit&nbsp;tests | 92 `@Test` functions | counted in `ios/FootnoteTests/` on 2026-12-05 at `35db385`; not run for this count |
| UI&nbsp;test&nbsp;methods | 50 | counted in `ios/FootnoteUITests/` on 2026-12-05 at `35db385`; not run for this count |
| Audited&nbsp;screens | 30, in 6&nbsp;configurations | `AccessibilityAuditUITests.swift`. Measured at `f71cf30` on 2026-11-29; the audit was not re-run |
| Comparison&nbsp;cases | 112 | `contracts/comparison-cases.json` |
| Groq&nbsp;limits&nbsp;in&nbsp;code | 768 output tokens per call; 7,000 DART source characters | `summaries.py` `_MAX_TOKENS`; `model.py` `MAX_SOURCE_CHARS` |

The [case study](docs/CASE_STUDY.md) covers the problem, the trade-offs and the failures found along the way; its tables are a dated record from 2026-11-20.

## Key decisions

The decision log is long. These entries carry most of the design:

- [D68]: the owner chose Groq's free tier and `qwen/qwen3.8-27b` for build-time summaries, after the first Gemini choice returned errors for a new account.
- [D78]: filings that are tables (preliminary results, dividends, unit sales, outlooks) take their figures from the table and their lines from fixed templates, with no model call.
- [D82]: consecutive 52/53-week fiscal years (Apple, NVIDIA, Costco) compare year over year when the ends sit within a week of the prior end's anniversary.
- [D84]: comparisons between companies use growth rates and margins only; an amount comparison across currencies is refused, and the gate fails on conversion code in the app.
- [D97]: a deterministic aligner checks every summary line against its source text, and a release blocks an `unsupported` line unless the owner accepts it.
- [D99]: six fixed questions on the company page, answered by code from the bundle with fixed sentences; "Should I buy this?" answers that the app gives no advice.
- [D101]: the source sentences behind each summary line ship in the bundle, and the app shows them under the line.
- [D108]: on iPad and Mac, Apple's on-device model maps a typed question to one of the six questions or to none, and never writes an answer.
- [D111]: the neutrality guard lets a digit through only in a label the filing itself uses; amounts, counts, percentages and durations still fail. [D112] closes three gaps D111 left.
- [D109], [D113] and [D114]: the owner left out the filings and annual-report sections whose summaries the guard withheld on every retry, from tracked lists; with them out, the release export builds and passes `verify --release`.

## Documentation

| Document | Contents |
|---|---|
| [PRODUCT.md](PRODUCT.md) | What the product is, who it is for, and its rules |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Modules, data flow, bundle contract, release gates |
| [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Setup, data build, tests |
| [Roadmap](docs/ROADMAP.md) | Owner testing and reader evaluation |
| [docs/CASE_STUDY.md](docs/CASE_STUDY.md) | Constraints, decisions, failures with real filings, summary quality |
| [docs/design/DESIGN.md](docs/design/DESIGN.md) | Visual system and screens |
| [Reader review](docs/research/2026-12-02-reader-review/index.html) and [competitor research](docs/research/2026-12-02-reader-review/competitors.md) | Six native before-and-after comparisons, a simpler company-page prototype, and findings from thirteen services |
| [docs/DECISIONS.md](docs/DECISIONS.md) and [docs/adr/](docs/adr/) | Decision ledger (the D numbers above) and architecture decisions |
| [CHANGELOG.md](CHANGELOG.md) | Changes |

The code was written by AI coding agents (Claude Code and Codex; each commit carries an `Agent:` trailer) working to the owner's product decisions, design picks and approvals. Footnote grew out of two earlier projects by the same owner, Filing Digest and Filing Agent; DECISIONS.md entries before [D59], ADRs 0001 to 0003 and [docs/history/](docs/history/) describe Filing Digest.

## My role

I set the filing scope and the rules for what Footnote says about each company. I approved the filing categories and coverage, chose Groq's free tier for generation, and approved templates for table filings and fixed questions for the company page. [D76], [D68], [D78], [D99].

I approved the summary wording that ships in both languages. I also decided when the neutrality guard should allow a label from a filing and which filings or sections to leave without summaries. [D111], [D113], [D114], [D131].

## License

Copyright (c) 2026 Michael Ju. All rights reserved.
No license is granted for use, copying, modification, or distribution of this code as of 2026-07-30. This repository is public for portfolio review purposes only.

[D59]: docs/DECISIONS.md#d59--filing-footnote-event-filings-in-scope--2026-11-17-proposed
[D68]: docs/DECISIONS.md#d68--groq-replaces-gemini-for-build-time-summaries--2026-11-18-accepted
[D69]: docs/DECISIONS.md#d69--source-text-cap-per-regulator--2026-11-18-accepted
[D71]: docs/DECISIONS.md#d71--output-that-never-becomes-valid-json-skips-the-section--2026-11-18-accepted
[D76]: docs/DECISIONS.md#d76--official-company-filings-wider-event-scope-ten-per-company-a-notices-row--2026-11-19-accepted
[D78]: docs/DECISIONS.md#d78--table-filings-get-their-figures-from-the-table-and-a-template-summary--2026-11-19-accepted
[D80]: docs/DECISIONS.md#d80--the-footnote-app-shell-replaces-the-filing-digest-app--2026-11-19-accepted
[D82]: docs/DECISIONS.md#d82--consecutive-5253-week-fiscal-years-compare-year-over-year--2026-11-19-accepted
[D84]: docs/DECISIONS.md#d84--figure-year-and-company-comparison-screens--2026-11-19-proposed
[D87]: docs/DECISIONS.md#d87--accessibility-audit-in-ui-tests-its-filters-and-figures-that-never-break--2026-11-19-proposed
[D88]: docs/DECISIONS.md#d88--the-owners-final-check-glossary-drafted-copy-d78d86-and-v01-scope--2026-11-19-accepted
[D97]: docs/DECISIONS.md#d97--every-summary-line-is-checked-against-its-source-text-before-release--2026-11-26
[D98]: docs/DECISIONS.md#d98--ux-review-wave-1-and-two-design-picks--2026-11-26-accepted
[D99]: docs/DECISIONS.md#d99--ask-about-this-company-fixed-questions-answered-from-the-bundle--2026-11-26-accepted
[D100]: docs/DECISIONS.md#d100--owner-picks-after-the-summary-regeneration--2026-11-26-accepted
[D101]: docs/DECISIONS.md#d101--the-source-sentence-behind-each-summary-line-ships-in-the-bundle--2026-11-26
[D102]: docs/DECISIONS.md#d102--source-sentences-are-cut-where-sentences-end-not-inside-a-name-or-a-wrapped-line--2026-11-26
[D103]: docs/DECISIONS.md#d103--source-sentences-start-where-a-sentence-can-start-and-pipeline-labels-are-not-sentences--2026-11-26
[D105]: docs/DECISIONS.md#d105--regenerated-summary-of-sec0001193125-26-216986-approved--2026-11-26-accepted
[D106]: docs/DECISIONS.md#d106--company-summary-card-and-design-picks-wave-2--2026-11-26-accepted
[D107]: docs/DECISIONS.md#d107--figure-tip-on-the-summary-card-source-sentence-label-in-ink-audit-one-type-per-call--2026-11-26-accepted
[D108]: docs/DECISIONS.md#d108--typed-questions-on-ipad-and-mac-mapped-on-the-device-to-the-six-fixed-questions--2026-11-27
[D109]: docs/DECISIONS.md#d109--owner-excluded-filings-and-dart20261030800867-left-out--2026-11-27
[D111]: docs/DECISIONS.md#d111--neutrality-guard-labels-report-type-endings-legal-%EB%A7%A4%EC%88%98%EB%A7%A4%EB%8F%84--2026-11-28
[D112]: docs/DECISIONS.md#d112--neutrality-guard-follow-up-to-d111-outlook-forms-plant-labels-judgement-words--2026-11-28
[D113]: docs/DECISIONS.md#d113--round-4-approvals-and-five-event-filings-left-out-of-the-release--2026-11-29-accepted
[D114]: docs/DECISIONS.md#d114--owner-excluded-annual-report-sections--2026-11-29-accepted
[D128]: docs/DECISIONS.md#d128--a-two-page-first-run-guide--2026-11-29-accepted
[D129]: docs/DECISIONS.md#d129--lighter-source-rows-the-sentence-opens-its-source--2026-11-29-accepted
[D130]: docs/DECISIONS.md#d130--an-about-screen-how-a-summary-is-made-the-data-and-the-refusal-reasons--2026-11-29-accepted
[D131]: docs/DECISIONS.md#d131--the-owners-attestation-for-the-cdd0466-approvals-launch-version-100-testflight-internal-only--2026-11-30-accepted
