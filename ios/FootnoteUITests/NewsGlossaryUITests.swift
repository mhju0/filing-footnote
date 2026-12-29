import SQLite3
import XCTest

/// Roadmap I10: the 공시 list and the 용어 glossary on the FootnoteKit fixture. The fixture's
/// glossary rows predate the `metric_` keys (D81), so the glossary tests open an edited copy
/// with the D81 keys; the text in it is test data, never shipped wording.
final class NewsGlossaryUITests: XCTestCase {
    private static let samsung = "dart:00126380"
    private static let dividend = "dart:20261029800101"
    private static let samsungQuarter = "dart:20261116000111"

    @MainActor private func launch(
        _ route: String, language: String = "ko", bundle: String? = nil, readingSuite: String? = nil,
        arguments: [String] = []
    ) throws -> XCUIApplication {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FOOTNOTE_READER_TEST_SUITE"] = readingSuite ?? "footnote-reader-tests-" + UUID().uuidString
        app.launchArguments = ["-FootnoteBundle", bundle ?? fixture, "-FootnoteOpen", route, "-language", language,
                               "-FootnoteSkipGuideAndTips"] + arguments
        app.launch()
        return app
    }

    /// A temporary copy of the fixture after `sql`.
    private func editedFixture(_ sql: String) throws -> String {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        let path = NSTemporaryDirectory() + "footnote-\(UUID().uuidString).sqlite"
        try FileManager.default.copyItem(atPath: fixture, toPath: path)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return path
    }

    /// The D81 keys: `metric_revenue`, and an entry for the dividend category.
    private func glossaryFixture() throws -> String {
        try editedFixture("""
            UPDATE glossary SET term_key = 'metric_' || term_key;
            INSERT INTO glossary (term_key, lang, term, plain, formal) VALUES
              ('category_dividend', 'ko', '배당', '시험용 배당 설명이에요.', NULL),
              ('category_dividend', 'en', 'Dividend', 'A test entry about dividends.', NULL);
            """)
    }

    @MainActor private func element(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor private func identified(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        app.reveal(element)
    }

    /// 공시: newest first under day headings with the weekday; inside a day, a company's
    /// filings sit under its name. A row opens the filing page.
    @MainActor func testFilingsListsDaysByCompanyAndOpensOne() throws {
        let app = try launch("news")
        XCTAssertTrue(identified("news-page", in: app).waitForExistence(timeout: 10))
        // The fixture's data date is Tuesday, November 17, so the 16th is yesterday.
        let yesterday = app.staticTexts["11월 16일 월요일 · 어제"]
        XCTAssertTrue(yesterday.exists)
        XCTAssertTrue(yesterday.isHittable)
        XCTAssertTrue(app.staticTexts["11월 2일 월요일"].exists)
        XCTAssertLessThan(yesterday.frame.minY, app.staticTexts["11월 2일 월요일"].frame.minY)
        // The filings sit in cards. In a plain list the heading spans the page.
        XCTAssertGreaterThan(yesterday.frame.minX, identified("news-page", in: app).frame.minX)
        // Nothing is followed yet: the list says it shows every company.
        XCTAssertTrue(identified("news-no-follows", in: app).exists)
        XCTAssertTrue(app.buttons["2곳 모두"].isSelected)
        let apple = identified("sec:0000320193-26-000024", in: app)
        XCTAssertTrue(apple.exists)
        XCTAssertTrue(apple.label.contains("애플"), apple.label)
        XCTAssertTrue(apple.label.contains("실적"), apple.label)
        XCTAssertGreaterThanOrEqual(apple.frame.height, 44)
        // No event filing is within seven days of the data date (Freshness covers events only).
        XCTAssertFalse(element("새 공시", in: app).exists)
        // The 16th's quarterly report sits under Samsung's name; the October 29 filings do too.
        let header = identified("news-company-dart:00126380", in: app)
        XCTAssertTrue(header.exists)
        XCTAssertTrue(identified("dart:20261116000111", in: app).exists)
        XCTAssertGreaterThanOrEqual(header.frame.height, 44)
        apple.tap()
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 5))
    }

    /// A company's name in 공시 opens its page. Back shows the list again, on the iPad beside the
    /// figure that was open over its report (ADR 0013), also after the company was added and
    /// taken out again.
    @MainActor func testCompanyNameInFilingsOpensItsPageAndBackReturns() throws {
        AuditFixture.prepareDevice(for: self)
        let app = try launch("news", language: "en")
        let name = identified("news-company-sec:0000320193", in: app)
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        // Left alone, the detail shows an event filing, so a report there was chosen.
        let report = identified(Self.samsungQuarter, in: app)
        let figure = identified("quarter-figure-page", in: app)
        if isPad {
            report.tap()
            let revenue = identified("quarter-revenue", in: app)
            XCTAssertTrue(revenue.waitForExistence(timeout: 5))
            revenue.tap()
            XCTAssertTrue(figure.waitForExistence(timeout: 5))
        }
        name.tap()
        let follow = identified("company-follow", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 5))
        if isPad { XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 5)) }
        // While Apple is the only added company, the list is without the Samsung report.
        follow.tap()
        XCTAssertEqual(follow.value as? String, "Added")
        follow.tap()
        XCTAssertEqual(follow.value as? String, "Not added")

        goBackToFilings(in: app)
        XCTAssertTrue(name.isHittable)
        if isPad {
            XCTAssertTrue(figure.waitForExistence(timeout: 5))
            XCTAssertTrue(report.isSelected)
            app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch.tap()
            XCTAssertTrue(identified("quarter-page", in: app).waitForExistence(timeout: 5))
        }
    }

    /// A company page opened from a filing stays when its company is taken out there, though
    /// 공시 then no longer lists the filing. On the iPad a kind chosen beside it moves the right
    /// column on.
    @MainActor func testTakingOutACompanyOpenedFromAFilingKeepsItsPage() throws {
        AuditFixture.prepareDevice(for: self)
        let app = try launch("news=\(Self.samsungQuarter)", language: "en",
                             arguments: ["-followedCompanyIDs", "(\"\(Self.samsung)\",\"sec:0000320193\")"])
        let filedBy = identified("filed-by", in: app)
        XCTAssertTrue(filedBy.waitForExistence(timeout: 10))
        filedBy.tap()
        let follow = identified("company-follow", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 5))
        XCTAssertEqual(follow.value as? String, "Added")
        follow.tap()
        XCTAssertEqual(follow.value as? String, "Not added")
        XCTAssertFalse(identified("company-page", in: app).waitForNonExistence(timeout: 2))
        app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch.tap()
        XCTAssertTrue(identified("quarter-page", in: app).waitForExistence(timeout: 5))
        guard isPad else { return }

        filedBy.tap()
        XCTAssertTrue(follow.waitForExistence(timeout: 5))
        identified("news-chip-reports", in: app).tap()
        XCTAssertTrue(identified("company-page", in: app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(filedBy.waitForExistence(timeout: 5))
        XCTAssertTrue(filedBy.label.contains("Apple"), filedBy.label)
    }

    /// Adding the open company narrows 공시 under its page to that company. The iPad keeps what
    /// is open beside the page, then shows the first filing of the narrowed list.
    @MainActor func testAddingACompanyOpenedFromFilingsKeepsWhatIsOpen() throws {
        AuditFixture.prepareDevice(for: self)
        let app = try launch("news", language: "en")
        let name = identified("news-company-\(Self.samsung)", in: app)
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        let apple = identified("sec:0000320193-26-000024", in: app)
        XCTAssertTrue(apple.exists)
        name.tap()
        let follow = identified("company-follow", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 5))
        let figure = identified("figure-page", in: app)
        if isPad {
            identified("summary-year", in: app).tap()
            XCTAssertTrue(figure.waitForExistence(timeout: 5))
        }
        follow.tap()
        XCTAssertEqual(follow.value as? String, "Added")
        if isPad { XCTAssertFalse(figure.waitForNonExistence(timeout: 2)) }

        goBackToFilings(in: app)
        XCTAssertFalse(apple.exists, "the list shows only the added company")
        if isPad { XCTAssertTrue(identified(Self.samsungQuarter, in: app).isSelected) }
    }

    @MainActor private func goBackToFilings(in app: XCUIApplication) {
        app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch.tap()
        XCTAssertTrue(identified("company-page", in: app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(identified("news-page", in: app).waitForExistence(timeout: 5))
    }

    /// 새 공시: the data date and the six days before it (the owner's rule).
    @MainActor func testFilingsTagsFilingsFromTheLastSevenDays() throws {
        let app = try launch("news", language: "en",
                             bundle: try editedFixture("UPDATE build_meta SET data_as_of = '2026-11-08'"))
        XCTAssertTrue(identified("news-page", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("Apple, US · SEC, Earnings, New", in: app).exists)
        XCTAssertFalse(element("Samsung Electronics, Korea · DART, Buyback, New", in: app).exists)
        XCTAssertTrue(app.staticTexts["Nov 8 Sun · today"].exists || app.staticTexts["Nov 2 Mon"].exists)
    }

    /// With no filing at all, the list says so and offers no kind chips.
    @MainActor func testFilingsEmptyState() throws {
        let app = try launch("news", bundle: try editedFixture("DELETE FROM filings"))
        XCTAssertTrue(identified("news-empty", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("최근 12개월 동안 낸 공시가 없어요.", in: app).exists)
        XCTAssertFalse(identified("news-chips", in: app).exists)
    }

    /// Kind chips carry the scope's counts, narrow the list, and 전체 restores it. Turning the
    /// iPad keeps the kind.
    @MainActor func testFilingsChipsFilterByKindAndRestoreAll() throws {
        AuditFixture.prepareDevice(for: self)
        let app = try launch("news", language: "en")
        let all = identified("news-chip-all", in: app)
        let payouts = identified("news-chip-holders", in: app)
        let earnings = identified("sec:0000320193-26-000024", in: app)
        let dividend = identified(Self.dividend, in: app)
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertEqual(all.label, "All 19")
        XCTAssertGreaterThanOrEqual(all.frame.height, 44)
        XCTAssertEqual(all.frame.minX, identified("news-scope", in: app).frame.minX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(payouts.frame.height, 44)
        // A dividend, two buybacks and a shareholder-value filing, all Samsung's.
        XCTAssertEqual(payouts.label, "Payouts 4")
        XCTAssertFalse(identified("news-chip-money", in: app).exists, "a chip with no filings is hidden")
        XCTAssertTrue(earnings.exists)

        payouts.tap()
        XCTAssertTrue(dividend.waitForExistence(timeout: 5))
        XCTAssertFalse(earnings.exists)
        XCTAssertTrue(payouts.isSelected)

        if isPad {
            addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .landscapeLeft }
            XCUIDevice.shared.orientation = .portrait
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(payouts.waitForExistence(timeout: 5))
            XCTAssertTrue(payouts.isSelected)
            XCTAssertFalse(earnings.exists)
        }

        all.tap()
        XCTAssertTrue(earnings.waitForExistence(timeout: 5))
        XCTAssertTrue(all.isSelected)
    }

    /// Past 40 rows 「더 보기」 adds the rest of the next page and then goes away.
    @MainActor func testFilingsShowMoreAddsRows() throws {
        let extra = try editedFixture("""
            INSERT INTO filings
            SELECT 'sec:copy-' || n, 'sec:0000320193', 'event', 'earnings', '8-K', NULL, 'Test filing ' || n,
                   date('2026-10-01', '-' || n || ' day'), NULL, 'https://example.test/' || n, 0, 'x'
            FROM (WITH RECURSIVE c(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM c WHERE n < 45) SELECT n FROM c);
            """)
        let app = try launch("news", bundle: extra)
        let more = identified("news-more", in: app)
        XCTAssertTrue(identified("news-page", in: app).waitForExistence(timeout: 10))
        for _ in 0..<40 where !(more.exists && more.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(more.exists)
        XCTAssertEqual(more.label, "24건 더 보기")
        XCTAssertGreaterThanOrEqual(more.frame.height, 44)
        more.tap()
        XCTAssertFalse(identified("news-more", in: app).waitForExistence(timeout: 2))
        let oldest = identified("sec:0000320193-25-000079", in: app)
        for _ in 0..<40 where !(oldest.exists && oldest.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(oldest.exists)
    }

    /// Following a company makes 담은 회사 the default scope after a relaunch; 모두 adds the others.
    @MainActor func testFollowCompanyThenReadItsFilingsAfterRelaunch() throws {
        AuditFixture.prepareDevice(for: self)
        let suite = "footnote-reader-tests-" + UUID().uuidString
        let app = try launch("company=\(Self.samsung)", language: "en", readingSuite: suite)
        let follow = identified("company-follow", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 10))
        XCTAssertEqual(follow.label, "Add to My companies")
        XCTAssertEqual(follow.value as? String, "Not added")
        XCTAssertGreaterThan(follow.frame.width, 55)
        XCTAssertLessThan(follow.frame.height, 85)
        follow.tap()
        XCTAssertEqual(follow.value as? String, "Added")
        app.terminate()

        let news = try launch("news", language: "en", readingSuite: suite)
        XCTAssertTrue(identified("news-page", in: news).waitForExistence(timeout: 10))
        XCTAssertFalse(identified("news-no-follows", in: news).exists)
        let apple = identified("sec:0000320193-26-000024", in: news)
        XCTAssertFalse(apple.exists, "the followed scope lists only Samsung")
        let payouts = identified("news-chip-holders", in: news)
        XCTAssertEqual(payouts.label, "Payouts 4")
        payouts.tap()
        let dividend = identified(Self.dividend, in: news)
        XCTAssertTrue(dividend.waitForExistence(timeout: 5))
        dividend.tap()
        XCTAssertTrue(identified("filing-page", in: news).waitForExistence(timeout: 5))
        let share = news.buttons["share-citation"]
        reveal(share, in: news)
        share.tap()
        let copy = news.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["Copy", "복사"]))
        XCTAssertTrue(copy.firstMatch.waitForExistence(timeout: 8))
        copy.firstMatch.tap()
        XCTAssertTrue(share.waitForExistence(timeout: 5))

        news.terminate()
        let restored = try launch("news", language: "en", readingSuite: suite)
        XCTAssertTrue(identified("news-page", in: restored).waitForExistence(timeout: 10))
        XCTAssertFalse(apple.exists)
        restored.buttons["All 2 companies"].tap()
        XCTAssertTrue(identified("sec:0000320193-26-000024", in: restored).waitForExistence(timeout: 5))
        XCTAssertEqual(identified("news-chip-all", in: restored).label, "All 19")
        restored.buttons["Added"].tap()
        XCTAssertEqual(identified("news-chip-all", in: restored).label, "All 12")
    }

    /// A followed company is listed under 내 회사 after a relaunch, and opens its page.
    @MainActor func testFollowedCompanyIsListedUnderMine() throws {
        let suite = "footnote-reader-tests-" + UUID().uuidString
        let app = try launch("company=\(Self.samsung)", language: "en", readingSuite: suite)
        let follow = identified("company-follow", in: app)
        XCTAssertTrue(follow.waitForExistence(timeout: 10))
        follow.tap()
        XCTAssertEqual(follow.value as? String, "Added")
        app.terminate()
        let mine = try launch("mine", language: "en", readingSuite: suite)
        let row = identified("company-\(Self.samsung)", in: mine)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertFalse(identified("mine-empty", in: mine).exists)
        row.tap()
        XCTAssertTrue(identified("company-page", in: mine).waitForExistence(timeout: 5))
    }

    /// 찾기 opens the glossary, which shows key terms first, then the rest by initial. A tap
    /// discloses the meaning and formal term.
    @MainActor func testFindOpensGlossaryWithPlainWordAndFormalTerm() throws {
        let app = try launch("find", language: "en", bundle: try glossaryFixture())
        let entry = identified("find-glossary", in: app)
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(identified("glossary-page", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(identified("glossary-index", in: app).label, "Jump to letter")
        let margin = identified("glossary-metric_operating_margin", in: app)
        XCTAssertTrue(margin.exists)
        XCTAssertTrue(margin.label.hasPrefix("Operating margin"), margin.label)
        // Key terms first in their fixed order (revenue before operating margin), then the
        // other terms by initial, so Dividend comes after both (2026-11-26 review, issue 12).
        let dividend = identified("glossary-category_dividend", in: app)
        let revenue = identified("glossary-metric_revenue", in: app)
        XCTAssertLessThan(revenue.frame.minY, margin.frame.minY)
        XCTAssertLessThan(margin.frame.minY, dividend.frame.minY)

        let definition = identified("glossary-definition-metric_operating_margin", in: app)
        XCTAssertFalse(definition.exists)
        XCTAssertGreaterThanOrEqual(margin.frame.height, 44)
        margin.tap()
        guard !isPad else {
            XCTAssertTrue(detailShows("Formal term: Operating income divided by revenue", in: app))
            return
        }
        XCTAssertTrue(definition.waitForExistence(timeout: 5))
        XCTAssertTrue(definition.label.contains("Formal term: Operating income divided by revenue"), definition.label)
        margin.tap()
        XCTAssertTrue(definition.waitForNonExistence(timeout: 5))
    }

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// On the iPad a tapped term opens in the detail column instead of under its row.
    @MainActor private func detailShows(_ text: String, in app: XCUIApplication) -> Bool {
        identified("glossary-detail", in: app).staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
            .waitForExistence(timeout: 5)
    }

    @MainActor func testGlossarySearchMatchesOtherLanguageAndClears() throws {
        let app = try launch("glossary", bundle: try glossaryFixture())
        let search = app.descendants(matching: .any)["glossary-search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("unmatched")
        XCTAssertTrue(identified("glossary-empty", in: app).waitForExistence(timeout: 5))
        let clear = app.buttons["glossary-search-clear"]
        clear.tap()
        XCTAssertTrue(identified("glossary-metric_revenue", in: app).waitForExistence(timeout: 5))

        search.tap()
        search.typeText("Dividend\n")
        let dividend = identified("glossary-category_dividend", in: app)
        XCTAssertTrue(dividend.waitForExistence(timeout: 5))
        XCTAssertEqual(dividend.label, "배당")
        XCTAssertFalse(identified("glossary-metric_revenue", in: app).exists)
        dividend.tap()
        if isPad {
            XCTAssertTrue(identified("glossary-detail", in: app).staticTexts["배당"].waitForExistence(timeout: 5))
        } else {
            XCTAssertTrue(identified("glossary-definition-category_dividend", in: app).waitForExistence(timeout: 5))
        }
    }

    /// The empty field is one line again after the text size changed under the open page, which
    /// the Dynamic Type audit does. A query longer than one line still makes it grow.
    @MainActor func testGlossarySearchIsOneLineAgainAfterATextSizeChange() throws {
        let app = try launch("glossary", language: "en", bundle: try glossaryFixture())
        let search = app.descendants(matching: .any)["glossary-search"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        let oneLine = search.frame.height
        try app.performAccessibilityAudit(for: .dynamicType) { _ in true }
        // XCTest waits for the page to settle after a tap, but not after an audit.
        let deadline = Date().addingTimeInterval(5)
        while abs(search.frame.height - oneLine) > 1, Date() < deadline { usleep(250_000) }
        XCTAssertEqual(search.frame.height, oneLine, accuracy: 1)

        search.tap()
        search.typeText("revenue from contracts with customers excluding every assessed tax")
        XCTAssertGreaterThan(search.frame.height, oneLine * 1.5)
        app.buttons["glossary-search-clear"].tap()
        XCTAssertEqual(search.frame.height, oneLine, accuracy: 1)
    }

    /// The figure screen's "용어 풀이 더 보기" opens the glossary at the metric's entry.
    @MainActor func testFigureLinkOpensItsEntry() throws {
        let app = try launch("figure=\(Self.samsung)|revenue|2025", bundle: try glossaryFixture())
        XCTAssertTrue(identified("figure-page", in: app).waitForExistence(timeout: 10))
        let more = app.buttons["more-in-glossary"]
        reveal(more, in: app)
        more.tap()
        XCTAssertTrue(identified("glossary-page", in: app).waitForExistence(timeout: 5))
        let entry = identified("glossary-metric_revenue", in: app)
        XCTAssertTrue(entry.waitForExistence(timeout: 2))
        XCTAssertTrue(entry.isSelected)
        XCTAssertTrue(identified("glossary-definition-metric_revenue", in: app).exists)
        XCTAssertFalse(identified("glossary-metric_operating_margin", in: app).isSelected)
    }

    /// A filing page links to the entry for its category.
    @MainActor func testFilingPageLinksToItsCategoryEntry() throws {
        let app = try launch("filing=\(Self.samsung)|\(Self.dividend)", bundle: try glossaryFixture())
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 10))
        let link = app.buttons["glossary-link"]
        reveal(link, in: app)
        XCTAssertTrue(link.label.contains("용어 풀이: 배당"), link.label)
        link.tap()
        XCTAssertTrue(identified("glossary-page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(identified("glossary-category_dividend", in: app).isSelected)
    }

    /// No glossary rows in the bundle: no row in 찾기 and no link (R-24); About stays.
    @MainActor func testNoGlossaryRowsHidesTheRowAndLinks() throws {
        let app = try launch("filing=\(Self.samsung)|\(Self.dividend)",
                             bundle: try editedFixture("DELETE FROM glossary"))
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["glossary-link"].exists)
        app.terminate()
        let find = try launch("find", bundle: try editedFixture("DELETE FROM glossary"))
        XCTAssertTrue(identified("about-open", in: find).waitForExistence(timeout: 10))
        XCTAssertFalse(identified("find-glossary", in: find).exists)
    }
}
