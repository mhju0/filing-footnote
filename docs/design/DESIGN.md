# Filing Footnote Visual System

Direction: professional and friendly, standard native look. Apple's own apps
(Stocks, Wallet, Settings) and Stripe or Mercury are the quality bar. Each screen
shows less and offers one obvious next tap. There is no themed metaphor. This
replaces the Ledger system inherited from Filing Digest. Older files under
`explorations/` and `logos/` stay as history. Product rules are in `PRODUCT.md`.

## Palette

| Token | Hex | Use |
|---|---|---|
| Pine | `#10645B` | Primary: actions, links, selected tab, category marks |
| Saffron | `#E9A23B` | Accent: only the "새 공시" tag, plus at most one highlight per screen. Text on it is Ink |
| Ink | `#152A31` | Text |
| Tint | `#E7F0EE` | Category mark and selected-row background |
| Background | `#F5F6F8` | Screen background |
| Muted | `#5B6475` | Secondary text |
| Line | `#E6E9EE` | Separators |

Measured contrast: white on Pine 7.01, Ink on Saffron 6.89, white on Ink 14.92,
Pine on Tint 6.04.

Dark appearance (2026-11-19):

| Token | Light | Dark |
|---|---|---|
| Pine | `#10645B` | `#5CC2B2` (text on Pine is Background) |
| Saffron | `#E9A23B` | `#E9A23B` (text on it stays Ink) |
| Ink (text) | `#152A31` | `#E9EEF0` |
| Tint | `#E7F0EE` | `#173A35` |
| Background | `#F5F6F8` | `#0E1315` |
| Surface (grouped rows) | `#FFFFFF` | `#192024` |
| Muted | `#5B6475` | `#9BA5B3` |
| Line | `#E6E9EE` | `#2A3237` |

Measured dark contrast: text on Background 15.99, on Surface 14.10; Muted on Background
7.51, on Surface 6.62; Pine on Background 8.74, on Surface 7.71, on Tint 5.80; Background
on Pine 8.74; Ink on Saffron 6.89. Every pair meets WCAG AA for body text.

App icon: the bracketed F mark (`logos/`) in white on Pine, full bleed, no gradient.
Platforms: iPhone tab bar; iPad and Mac sidebar, content and detail columns
([ADR 0008](../adr/0008-native-multiplatform-app.md)). With nothing chosen, the detail
column shows the company's newest event filing on a company page, and in 공시 / Filings the
newest event filing, or the list's first filing when the list does not hold it (D124). In
내 회사 / My companies and 찾기 / Find it asks the reader to choose a filing, and in the glossary
a term. On the Mac each pushed page brings its own Back button; the window shows one, for the
newest page (D143).

## Rules

- SF system fonts only. Numbers use tabular figures.
- Layout floor is iPhone mini (375 pt wide). Targets are at least 44 pt.
- Korean normally wraps between words (`keep-all` behaviour). At accessibility sizes the company heading keeps the reader’s font size. An issuer name wider than the column may wrap between Hangul syllables so the full legal name remains visible.
- Direction is a ▲ or ▼ glyph plus a word ("▲ 6.4% 늘었어요", "▼ 3.45% 줄었어요"), in the
  text colour, never colour alone (D106, replacing the G1 sign-and-word rule). No change
  shows no glyph ("0.00% 변동 없어요"). VoiceOver reads words, not the glyph: "증가" /
  "increased", "감소" / "decreased". A calculation's own result keeps its arithmetic sign.
  Korean markets read red as up, so up and down do not use red or green.
- Category tags carry an SF Symbol before the word, in the same Pine on Tint (D106). On a
  chosen row, which is Tint itself, a tag stands on Surface.
- A card the app draws next to a list's own cards, such as "Filed by", has their corners: 26
  points from iOS 26, 10 before. A note under a section starts where the section's heading
  starts; on the Mac no line is drawn under it.
- Motion is brief and native (D106): digits roll in place when a figure's text changes, and
  expanding rows take a quarter-second snappy spring with no bounce. With Reduce Motion
  on, nothing moves. A selection haptic marks only the 한국 / 미국 control and the follow toggle.
- Not used: cream backgrounds, italic accents, monospace labels. Capsule buttons are allowed for
  the follow toggle and filter chips (D137).
- Dynamic Type, VoiceOver labels on every figure and control, light and dark. Secondary
  captions (the intro line, a row's second line, source and context lines, the data footer)
  stop growing at the first accessibility size; titles, origin tags, headline figures and
  changes keep growing (D124).

## Tabs

내 회사 · 공시 · 찾기 (D137, ADR 0013). The glossary and About live in 찾기.

> D137 (2026-12-07) adopts the simple5 redesign. Where the screen table below disagrees
> with D137 (tabs, company page order, questions, the guide and tips, market-cap sort, the
> market picker, year compare), D137 wins. No charts or count graphics anywhere.

## Screens

The flow is filing-first (`PRODUCT.md`). Every limit below is a maximum; a part with no
data is removed, never shown empty. Picks are from the design canvas: G1 boards 1–10 all A
(2026-11-18, owner), boards 11A, 12A, 13 and 14–20 (2026-11-19, owner).

| Screen | Shows | One tap away | Never shown |
|---|---|---|---|
| Find (찾기, D137) | The system search field (company or ticker, both markets; below the companies, up to 5 recent filings whose type or title matches and up to 5 glossary terms, D106); Korea / US browsing by name: company name, origin and ticker, with 「내 회사」 on the followed ones; the glossary and About at the end; the data date | Company page, a filing or term from the search, glossary, About | Market commentary |
| Filings (공시, D137) | Followed or all companies; filing-kind chips with counts; day sections grouped by company, 40 rows and then more; under a title, the first line of its approved summary when there is one (D106) | Filing page, company page | Market commentary |
| Glossary | Term search and letter or initial jump; definitions expand on iPhone; 앱 정보 / About as the last row (D130) | Definition on iPad and Mac | |
| About (D130) | A sheet: the app name and what it covers; how a summary is made in four steps (model draft, rule checks, source match, owner approval) and that figures come from the regulators' data; the data date and sources, the build (release, preview or development) and the version; no advice and offline except the original; the reasons a comparison is refused; show the welcome again | | Model names, prompt versions, scores |
| Company page | The summary card first (D106): the newest annual revenue rounded, the exact amount below, its change against the year before and its source; then the newest quarter's revenue, operating income and net income against the same quarter a year earlier, with one fixed sentence and its source. Then the five newest filings, each with the first line of its approved summary when there is one, and the link to the full list (D137), and five questions to ask (D99, D137) as wrapping rounded-rectangle buttons, Pine on Surface with a Line border; on iPad and Mac where the on-device model runs, a question field above them (Surface, Line border, Pine while focused) with a Pine ask button, a line when no question fits, and a muted note (D108); insider row (later); data date | Annual figure, quarter report, a filing, the full list, an answer | Price, news, analyst views, scores |
| All filings of a company (D137, D138) | Up to 2 periodic reports with one figure each; up to 10 filings grouped by month (tag, date, title, and the approved summary's first line only where two titles repeat); notices row; earlier filings; the link to DART or SEC and a note on what the list covers | A filing, notices sheet, all filings on DART or SEC | |
| Answer | Company and question; fixed sentences in a card; the company's business lines; the latest quarter's and year's figures against a year earlier, each block with its source filing; related questions after a deflection; how answers are made | Source filing, outlook filing, exact amounts on tap | Advice, estimates, judgement words, a figure for a future period |
| Filing page | Tag and status, title, date; outlook banner (outlook only); up to 3 sentences, each opening its source sentence on tap (D101, D129); how they were written; up to 6 numbers; up to 2 related filings; original | Glossary, other versions, each sentence's verbatim source | Model confidence, judgement words, a gap against a forecast, support scores or verdict words |
| Quarter report | One fixed sentence on revenue (the answers' own), then 3 figures, each against the same quarter last year; related preliminary filing; IR materials link | Quarter figure detail leads with its rounded amount, the exact amount below and the comparison period; its fiscal label names the calendar months ("Q3 FY2026 · Mar 29–Jun 27"); exact amounts, dates and calculation are expandable | Quarter-on-quarter change, charts |
| Annual at a glance | One line, then 무슨 사업, 무엇이 바뀌었나, 회사가 꼽은 위험, 핵심 숫자 | Figure, compare | |
| Notices sheet | Medium-detent sheet: date, title, related filing, original link | | Summaries |
| Insider and ownership (later) | 12-month counts, then a dated list: person, role, shares | Each report on DART | Net buying or selling words, commentary |
| Figure | Meaning, earlier years as a list, calculation | Compare | |
| Compare | With last year or another company (growth and margin only, caveat on standards and year-ends); refusal says why and what is possible | Calculation | Currency conversion |

Details:

- Company page: the latest five filings, then 「N건 모두 보기」 to the full list (D137). There
  the periodic reports come first, and the list ends with a note on what it covers and a
  link to every filing on DART or SEC. The page's subtitle is the ticker and the data date
  ("005930 · 2026년 11월 18일까지 낸 공시 / 005930 · Filings up to Nov 18, 2026").
- 새 공시 / New: only on event filings made within 7 days of the data date. Annual,
  half-year and quarterly reports never carry it, and neither do the companies in 찾기 / Find (D98).
- Notices row: "안내 공시 N건 / N notices", counting notices filed in the same span as
  the listed filings; hidden when there are none.
- Event filing order: issuer, title, date and original-source actions (D133), then sentences and numbers. Results, dividend and buyback filings put the numbers above the sentences (D126). Form and receipt number expand in Filing details at the end.
- Source sentence (D101, D129): the summary line itself opens its source sentence; a small
  Muted "출처 / Source" mark and a `chevron.down` that turns over sit at its trailing edge,
  or under it at the accessibility sizes, closed by default. With two or more sourced lines, the section header has one Pine
  "출처 모두 보기 / Show all sources" control ("출처 모두 접기 / Hide all sources" once all
  are open). Open, a line shows the language and the filing's name
  ("한국어 원문 · 자기주식 취득 결정"), then the excerpt verbatim in the filing's
  language beside a thin Muted rule. A partly supported line looks the same. A template
  line says it was written from a fixed sentence with the filing's table values. A line
  without a source row, and every line of a schema 4 bundle, has no disclosure.
- Company outlook: banner saying it is the company's forecast; a corrected forecast shows
  old and new values side by side; the filing's own prior-year target and result may be
  shown, but the app computes no gap.
- Clarification: the press report as quoted, the company's answer, its status and the
  re-filing due date, and earlier answers to the same report.
- Corrected filings: 정정됨 / Corrected tag; the corrected version shows, the first opens
  from "다른 버전 / Other versions".
- G1 picks: language switch is a globe "EN" button in the nav bar (on the Mac, one button
  at the trailing end of the window toolbar, D98); earlier years are a
  list; the compare-company picker is one list by market; direction is sign plus word with no
  colour (superseded by D106: glyph plus word); a restated figure has a 정정됨 / Restated tag beside the value and a note below.
- The quarter figure shows the original quarterly report before exact figures and calculation. The annual figure link stays labelled separately. Refusals have no calculation.
- State copy (board 19, approved): data date; "the 10 newest filings from the last 12
  months"; fewer than ten ("these are all N filings"); summary in review; numbers section
  hidden when empty; outlook without figures; corrected filing; notices row hidden.
  There is no loading or offline state because the app reads a bundled file.
- 2026-11-26 UX review and design picks (D98):
  - Glossary order: 자주 보는 용어 / Key terms (revenue, operating income, net income, EPS,
    operating margin) first, then the dictionary by initial. (D130 moved the reasons a
    comparison is refused to 앱 정보 / About.) A jump menu of at least 44 pt is in the toolbar on
    every platform; current iOS also keeps the native index.
  - Figure screen: the headline is rounded as on the company page ("333조 6,059억원");
    the exact amount sits on a smaller line below ("정확한 금액 333조 6,059억 3,800만원" /
    "Exact amount …"). VoiceOver reads the exact amount.
  - A gap between two rates is written "4.18%포인트" / "4.18 percentage points", never
    "%p" or "pp", and links to its glossary entry.
  - Mac copy says 선택하면 / Select where touch screens say 누르면 / Tap. Section notes wrap.
  - Mac disclosure rows keep their chevron inside the row inset. Rows of full-width buttons
    have no separator.
  - An empty search in 찾기 / Find and an empty 공시 / Filings use the system empty state with a
    magnifying glass and the app's own bilingual copy. An empty glossary search is one plain
    sentence.
- 2026-11-26 design picks, wave 2 (D106):
  - Summary card (direction 1 B): one card at the top of the company page. Its figures,
    sentences and formatter are the answers' own (`CompanyAnswerer`), so the card, the
    quarter report and an answer never show a figure two ways. A missing report or figure
    is said in the answers' fixed words, never shown as zero. The year row opens the
    annual revenue figure; the quarter row opens the quarter report.
  - A second, smaller line under a filing title is only ever an approved summary's first
    line: on every row in 공시 / Filings, every search result and a company page's five newest
    filings (D137) that has one, and in a company's full list only where titles repeat. No
    approved summary, no second line.
  - Headline amounts (direction 9 B) are rounded in 억/조 or billions with the exact
    amount on a smaller line below: the figure screen, the quarter figure and the card.
  - Category symbols (direction 7 B), one table for the owner's one-time approval:

    | Category | Symbol | Category | Symbol |
    |---|---|---|---|
    | 실적 / Earnings | `chart.bar` | 소송 / Legal | `building.columns` |
    | 판매 대수 / Unit sales | `shippingbox` | 회사 전망 / Company outlook | `binoculars` |
    | 자사주 / Buyback | `arrow.triangle.2.circlepath` | 주주가치 / Shareholder value | `person.2.circle` |
    | 배당 / Dividend | `banknote` | 주주총회 / Shareholder meeting | `person.3` |
    | 증자·사채 / Capital | `chart.pie` | 생산·사고 / Operations | `gearshape.2` |
    | 인수·계약 / Deals and contracts | `signature` | 대여·보증 / Loans and guarantees | `arrow.left.arrow.right` |
    | 경영진 / Leadership | `person.crop.circle` | 경영사항 / Management matters | `briefcase` |
    | 해명 / Clarification | `questionmark.bubble` | 사업보고서 / Annual report | `doc.text` |
    | 분기 보고서 / Quarterly report | `calendar` | | |

## First-run guide and tips (D104)

Removed by D137: one welcome page with a company picker took their place. Kept as a record.

Owner picks of 2026-11-26 (first-run guide and tips study: q1 A, style D, reopen A,
tips E, timing B). The copy is the owner's and is not reworded.

- Guide: two pages since D128 (four before), shown once on the very first launch, over
  기업 / Companies. A full-screen cover on iPhone, a form sheet on iPad, a 520 × 620 sheet
  on Mac. Page one shows the real company page and page two a figure with the filing it
  came from, both drawn by the app's own views at a fixed text size from the bundle, so
  they follow the language, the appearance and the data. The art is pinned at the top;
  the title and body sit under it, and page one adds a line on what the app covers ("한국과
  미국 기업 N곳의 공시를 인터넷 없이 읽을 수 있어요."). The copy reuses the approved pages: page
  one is p1's title over p3's body, page two is p2. Every page has the globe language
  button at the top leading edge (D124) and 건너뛰기 / Skip at the top trailing edge (Esc on a keyboard), page dots (one adjustable VoiceOver element,
  "페이지 1/2"), and a full-width Pine button: 다음 / Next, then 시작하기 / Get started.
  iPhone and iPad swipe between pages; ← and → work with a keyboard. Pages slide; with
  Reduce Motion, Next, the dots and the arrow keys change pages without animation. At
  accessibility sizes the art is left out, the text scrolls with its scroll bar shown and
  flashed when the page appears, and the button stays pinned.
- Skip, Get started and closing the sheet mark the guide seen; quitting the app mid-guide
  does not. It reopens from "Footnote 안내 다시 보기 / Show the Footnote guide again", the
  last row of 앱 정보 / About (D130; before, the last row of 용어 / Glossary), and from
  Help ▸ Footnote 안내 / Footnote Guide.
- Tips: TipKit popovers on the one control they explain, never a centred pop-up or a
  sheet. An inline TipView is for a tip about a whole screen; none of the kept tips is one.
  At most one new tip a day; none while the guide is up; ✕ or using the feature ends a tip
  for good, and one ignored on three visits retires.

| Tip | On | Shows from | Ends when |
|---|---|---|---|
| 숫자를 누르면 출처가 보여요 / Tap a figure to see its source | The summary card's year figure (D107), beside it on the Mac (macOS 26 or later) so the company name stays in view; on a page whose card has none, the first report row | Second company page | A figure or report is opened |
| 질문을 눌러 보세요 / Tap a question | The first question to ask | Third company page, after the figure tip ends | A question is tapped |
| 작년과 비교해 보세요 / Compare with last year | 작년과 비교 on the figure screen | Second figure screen | Either comparison is opened |
| 공시 종류로 골라 보기 / Filter by filing type | The News filter | Second visit to 소식 / News | A filing type is chosen |

## Returning to a filing (D132)

- The company page places the follow toggle below its dated company header; the newest
  filings are in its latest five (#128 removed the Latest filing shortcut, D138). Followed
  directory rows show 「내 회사」 and say it (D137).
- 공시 / Filings shows the followed companies or every company as one dated feed (D137). The
  filing-kind chips apply within the current scope. With no company followed it lists every
  company and says so.
- The full cutoff date is visible on 찾기 and About. Quarter headings in the summary and
  answers include the period's year. Search accepts companies, topics, report forms and receipts.
- Original filing includes Share filing citation alongside the existing web link. The shared
  text identifies the document in the current language and preserves its official URL.

## Browse and verify (D133)

An active company search starts with matches. The edition information stays in the footer.
「N건 모두 보기」 on the company page opens the full list: its reports, then its events (D137).
An event filing keeps its date, issuer and official source actions together. Form and receipt
details follow the filing content. Annual figures place the period and unit beside the value.
Copy figure on annual and quarter detail copies the amount and its source in one action.
