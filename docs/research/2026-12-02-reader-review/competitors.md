# Thirteen ways to read a company filing

Filing Footnote product research, December 2, 2026. This study extends the [November financial-app review](../2026-11-23-financial-app-ux.md). The comparison starts from Footnote at `08477f0`. The native changes are described in the [reader review](index.html).

The reader in mind knows a company by name. They want to find a recent disclosure, understand the amount or change, and bring its original source into a conversation, class assignment or research note. A reader who needs every filing the instant it arrives has a different job. The coverage and publication cadence matter as much as the interface for that reader.

The observations below come from first-party guides and public product pages. A documented workflow is evidence of a capability. The tradeoffs and transfer decisions are our judgments for Footnote’s audience. Competitor subscription entitlements, behind-login mobile behavior, speed and outcomes with real users were outside this comparison.

## Official disclosure systems

### DART and English DART

**What a reader can do.** Search by company, report or section heading, refine the date or filing type, then open the disclosure. The Financial Supervisory Service also documents registering a company in the mobile app’s My공시 area for submission notifications. [DART integrated search](https://dart.fss.or.kr/dsab007/main.do) · [FSS mobile alerts and English filings FAQ](https://dart.fss.or.kr/guide/main.jsp?menu=300)

**Strength and cost.** DART is the first place to verify a Korean filing and a better fit for prompt alerts. Its own FAQ says voluntary English filings cover a subset of disclosures and points readers to the Korean original. A beginner must also recognize regulatory terminology to choose a filter.

**Footnote decision.** Support a company plus an ordinary topic in either language, and retain the original receipt number when a reader shares the filing. Footnote’s dated edition cannot tell the reader that nothing else has been filed since the cutoff. Show the cutoff year at the point of reading.

### KRX KIND

**What a reader can do.** Look up a listed company, select a date range, inspect final reports, or browse detailed categories such as dividends and contracts. The public company-search interface offers an Excel export. [Company disclosure search](https://kind.krx.co.kr/disclosure/searchdisclosurebycorp.do?method=searchDisclosureByCorpMain) · [Detailed disclosure search](https://kind.krx.co.kr/disclosure/details.do?method=searchDetailsMain) · [Integrated search](https://kind.krx.co.kr/disclosure/searchtotalinfo.do?method=searchTotalInfoMain)

**Strength and cost.** Formal categories and a final-report control help someone checking whether a disclosure was corrected. KIND explains that its integrated search omits shareholding disclosures and points to other search routes. Readers need to understand which search they are using.

**Footnote decision.** Let readers combine their chosen companies with one filing type. Keep the existing corrected badge. A later correction history needs the old and new receipt IDs and a verified relationship between them before Footnote can say what changed.

### SEC EDGAR

**What a reader can do.** Search by company, ticker or CIK, then use the full-text interface to combine terms with a company, date or form. The SEC also offers a latest-filings list, including submissions beyond Footnote’s curated universe. [EDGAR search tools](https://www.sec.gov/search-filings) · [Full-text search FAQ](https://www.sec.gov/edgar/search/efts-faq.html)

**Strength and cost.** The authoritative corpus and precise identifiers are valuable when someone already has an accession number. The full-text FAQ describes phrase and proximity search and says it does not support natural-language queries. Learning form names adds work for casual readers.

**Footnote decision.** Accept an accession or DART receipt number pasted into the ordinary search box, and accept a company plus a form such as `AAPL 10-K`. Keep the original link for archive searches beyond the local edition. The local search indexes titles, forms, periods and categories, rather than every word of the filing body.

## Consumer investing apps

### Apple Stocks

**What a reader can do.** Find a ticker, add it to a watchlist, and switch or reorder lists. Apple documents syncing lists across signed-in devices. Opening a symbol brings up a chart, company details and news. [Manage watchlists](https://support.apple.com/en-euro/guide/iphone/iph4fff7afb5/27/ios/27) · [Check stocks on iPhone](https://support.apple.com/en-ie/guide/iphone/iph1ac0b1bc/ios)

**Strength and cost.** A familiar company becomes a reusable entry point. Multiple lists and cross-device sync serve people with many symbols. For an eighteen-company filing collection, list naming and administration would take up space before a reader gets to a document.

**Footnote decision.** Implement one device-local list, with the same follow state available on the company page and in News. The tradeoff is that choices have to be made again on a second device. Add account or cloud sync only after testing that need.

### Naver Securities notifications

**What a reader can do.** Naver’s help center describes securities notifications for price changes and major news, including disclosures. The documented entry point is a general-purpose app notification channel. [Naver Help on notification types](https://help.naver.com/service/14773/contents/8115?lang=ko&osType=COMMONOS)

**Strength and cost.** Notices can reach readers in a service they already check. For someone looking for one specific company filing, a channel that also carries price and news events has a broader purpose. The help page establishes notification types only. It does not establish how the full securities app handles citations or offline reading.

**Footnote decision.** A focused in-app reading list is feasible now. Push notifications require a reliable ingest service, a freshness policy and consent. Sending an alert for a filing found weeks later in a bundled edition would create the wrong expectation.

### TradingView

**What a reader can do.** Organize symbols into watchlist sections, sort them and add notes. A list alert applies its condition to individual symbols and follows additions and removals from the list. [Watchlist guide](https://www.tradingview.com/support/solutions/43000745825-mastering-the-tradingview-watchlists/) · [List-wide alerts](https://www.tradingview.com/support/solutions/43000739708-watchlist-alerts-your-trading-edge/)

**Strength and cost.** One preference can apply to many symbols without maintaining parallel rules. Market indicators, price conditions and manual sections would make a filing reader’s initial setup much more demanding.

**Footnote decision.** Apply the selected filing type across the whole followed set. Filter the full eligible event collection before taking the first thirty rows. Otherwise a quieter company can disappear behind thirty newer events from other issuers.

### Simply Wall St

**What a reader can do.** Read the Snowflake company graphic across five dimensions. Each dimension is built from six checks. Its watchlist also allows notes and email updates, including dividends and earnings. [How the Snowflake works](https://support.simplywall.st/hc/en-us/articles/360001740916-How-does-the-Snowflake-work) · [Watchlist guide](https://support.simplywall.st/hc/en-us/articles/8273417841935-Getting-Started-With-Watchlist)

**Strength and cost.** A consistent visual gives a novice an immediate point of entry. A composite score incorporates the provider’s criteria and weighting. It answers a different question from how much revenue a company reported and for which period.

**Footnote decision.** Give an exact, dated fact the largest type on the company page. Keep the change in words and retain the calculation one level deeper. Personal research notes are a plausible future addition, but a shareable citation already fits readers who keep notes elsewhere.

## Research and monitoring platforms

### Quartr

**What a reader can do.** Follow companies, receive daily or weekly recaps of their events and jump from a recap item to the underlying material. Quartr also lists filings, slides, transcripts and slide-history comparison. [Daily and weekly recaps](https://quartr.com/features/daily-and-weekly-recaps) · [Quartr features](https://quartr.com/features)

**Strength and cost.** It ties a return visit to identifiable company events. The breadth of calls, slides and transcripts is useful for IR research but would mix different kinds of evidence in a service that promises official filings.

**Footnote decision.** Implement the smallest useful loop: follow a company, open its event filings in News, and reach the cited filing. A future “since your last edition” recap requires two verified editions and stable keys. A new calendar date alone does not establish new content.

### TIKR

**What a reader can do.** Build a watchlist, review its events, filings and transcripts, and compare company metrics. TIKR also explains that its data provider can recategorize reported line items, and that analyst estimates use a separate adjusted basis. [Watchlist workflow](https://support.tikr.com/hc/en-us/articles/5365387794203-How-to-set-up-a-watchlist-on-TIKR) · [Explanation of financial data sources](https://support.tikr.com/hc/en-us/articles/5403705233947-What-is-the-source-of-your-data-Why-is-there-a-potential-error-in-the-financial-data)

**Strength and cost.** Normalization can make a comparison easier to scan. It can also leave a reader asking why a displayed number differs from the issuer’s statement. This is a real cost for someone who must cite the reported amount.

**Footnote decision.** Retain filing-period, basis, currency, and exact amounts. Put the calendar year directly into the quarter heading. Defer broad peer ranking. Cross-company amounts in different currencies still lack a defensible common basis in this product.

### Koyfin

**What a reader can do.** Monitor watchlists and set alerts for document publication, including filings, press releases and earnings transcripts. Koyfin describes delivery across desktop, mobile or email and offers portfolio-level news and alerts on mobile. [Alerts](https://www.koyfin.com/features/alerts/) · [Mobile app](https://www.koyfin.com/mobile-app/)

**Strength and cost.** A reader monitoring many issuers can discover a document without polling each one. Reliable alerts increase the product’s operating obligations. A missed or delayed notification is material for that use case.

**Footnote decision.** Display which edition the reader has and give them a direct latest-filing shortcut. Prioritize verified edition updates ahead of alert delivery. Propose a visible update history if the owner commits to a cadence.

### Stock Analysis

**What a reader can do.** Examine financial statements and choose among available data sources. Its documentation explains source and download differences. Its changelog records transcript summaries, audio and related filing access. [About the financial data](https://stockanalysis.com/help/data-and-downloads/about-our-data/) · [Product changelog](https://stockanalysis.com/changelog/)

**Strength and cost.** Longer financial series and downloadable data suit spreadsheet work. A provider change can alter displayed figures or history. Someone reconciling a value to one filing must then track which provider and reporting basis they used.

**Footnote decision.** Preserve the exact/rounded distinction and company-specific fiscal periods. Start reusable output with a filing citation. A later “copy figure with period and basis” action would address the spreadsheet use case without introducing a second data vendor.

## Document research tools

### BamSEC

**What a reader can do.** Search within a company’s filings and transcripts, link directly to selected text or a table, or generate a redline between two filings. The comparison view includes table changes. [Getting started](https://help.bamsec.com/hc/en-us/articles/45645740053011-Getting-Started-Guide) · [Link to text or tables](https://www.bamsec.com/features/link-to-text) · [Compare filings](https://help.bamsec.com/hc/en-us/articles/45647034214163-Compare-Filings)

**Strength and cost.** A colleague can revisit the exact passage under discussion. Redlines save reading time when documents use comparable structures. Translating this to bilingual filings requires stable locations and care around amendments, reordered tables and translations.

**Footnote decision.** Implement a reusable document citation containing the issuer, report title, filing date, regulator, receipt and official URL. Existing in-app sentence excerpts establish a stronger link where available. A shared document URL still opens the whole document. Exact-passage sharing and a correction diff are separate future deliverables.

### AlphaSense

**What a reader can do.** Follow a citation from an answer into a source passage, save searches and receive alerts. The iOS guide describes downloaded PDF documents on iPad, with offline viewing, search and markup. It explicitly limits offline PDF search to word or phrase search. [AlphaSense on iOS](https://help.alpha-sense.com/hc/en-us/articles/42253345516435-AlphaSense-on-iOS) · [Saved searches and alerts](https://help.alpha-sense.com/hc/en-us/articles/41815267178899-Save-Searches-and-Create-Email-Alerts-in-AlphaSense)

**Strength and cost.** A reader can move from a synthesis to evidence and annotate a saved document. Downloaded originals require storage, document-management choices and source-format support. The provider itself distinguishes the capabilities of local and broader search.

**Footnote decision.** Keep approved text, structured figures, glossary and supported source excerpts readable offline. Make the official web link and citation export separate actions. Try a saved excerpt before pursuing full PDF mirroring or free-form conversational answers.
