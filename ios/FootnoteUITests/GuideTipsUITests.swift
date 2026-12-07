import XCTest

/// The first-visit welcome page and the tips (D104, D137): the welcome shows on first launch
/// only, picking companies and continuing ends it, it reopens from About, and no tip shows
/// while it is up. Each test
/// resets the guide flag and TipKit's datastore through debug launch arguments.
final class GuideTipsUITests: XCTestCase {
    private static let samsung = "dart:00126380"

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor private func launch(_ arguments: [String], bundle: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FootnoteBundle", bundle] + arguments
        app.launch()
        return app
    }

    @MainActor private func identified(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @MainActor private func text(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    @MainActor func testFirstLaunchWelcomePickAndReopen() throws {
        AuditFixture.prepareDevice(for: self)
        let bundle = try AuditFixture.glossaryBundle(for: self)
        var app = launch(["-FootnoteResetGuide", "-language", "ko"], bundle: bundle)

        // First launch: the welcome is up, with its promise and the continue button.
        let welcome = identified("welcome", in: app)
        XCTAssertTrue(welcome.waitForExistence(timeout: 10))
        XCTAssertTrue(text("사라, 팔라 하지 않아요", in: app).exists)
        let start = app.buttons["welcome-start"]
        XCTAssertTrue(start.exists)
        XCTAssertEqual(start.label, "둘러보기")

        // Picking a company changes the button's count; continuing lands on 내 회사 with its card.
        let pick = identified("welcome-pick-\(Self.samsung)", in: app)
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        pick.tap()
        XCTAssertTrue(start.waitForLabel("1개 회사로 시작하기"))
        start.tap()
        XCTAssertTrue(welcome.waitForNonExistence(timeout: 5))
        XCTAssertTrue(identified("company-\(Self.samsung)", in: app).waitForExistence(timeout: 5))

        // The next launch does not show it again.
        app.terminate()
        app = launch(["-language", "ko", "-FootnoteOpen", "glossary", "-FootnoteScroll", "bottom"], bundle: bundle)
        let row = app.buttons["about-open"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertFalse(identified("welcome", in: app).exists)

        // The glossary's last row opens 앱 정보, whose last row reopens the welcome (D130).
        if !row.isHittable { app.swipeUp() }
        row.tap()
        let reopen = app.buttons["guide-reopen"]
        XCTAssertTrue(reopen.waitForExistence(timeout: 5))
        for _ in 0..<4 where !reopen.isHittable { app.swipeUp() }
        reopen.tap()
        XCTAssertTrue(identified("welcome", in: app).waitForExistence(timeout: 5))
        app.buttons["welcome-start"].tap()
        XCTAssertTrue(identified("welcome", in: app).waitForNonExistence(timeout: 5))
    }

    /// Every tip is forced on, yet none shows until the guide closes.
    @MainActor func testNoTipWhileTheGuideIsUp() throws {
        AuditFixture.prepareDevice(for: self)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        let app = launch(
            ["-FootnoteResetGuide", "-FootnoteResetTips", "-FootnoteShowAllTips", "-FootnoteOpen", "news",
             "-language", "en"],
            bundle: fixture)
        XCTAssertTrue(identified("welcome", in: app).waitForExistence(timeout: 10))
        let tip = text("Filter by filing type", in: app)
        XCTAssertFalse(tip.waitForExistence(timeout: 3), "a tip showed while the guide was up")

        app.buttons["welcome-start"].tap()
        XCTAssertTrue(identified("welcome", in: app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(tip.waitForExistence(timeout: 5), "the News tip did not show after the guide closed")
    }

    /// The figure tip points at the summary card's year figure, at the top of the company
    /// page (D107), not at a report row further down.
    @MainActor func testFigureTipIsOnTheSummaryCard() throws {
        AuditFixture.prepareDevice(for: self)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        let app = launch(
            ["-FootnoteResetGuide", "-FootnoteResetTips", "-FootnoteShowAllTips", "-FootnoteOpen",
             "company=dart:00126380", "-language", "en"],
            bundle: fixture)
        XCTAssertTrue(identified("welcome", in: app).waitForExistence(timeout: 10))
        app.buttons["welcome-start"].tap()

        let tip = text("Tap a figure to see its source", in: app)
        XCTAssertTrue(tip.waitForExistence(timeout: 10), "the figure tip did not show")
        let year = identified("summary-year", in: app)
        XCTAssertTrue(year.exists)
        // A popover sits just above or below the control it explains.
        let gap = max(tip.frame.minY - year.frame.maxY, year.frame.minY - tip.frame.maxY)
        XCTAssertLessThan(gap, 120, "tip \(tip.frame) is not next to the year figure \(year.frame)")
    }

    /// From a reset datastore, the News filter tip waits for the second visit to News (its
    /// own rule).
    @MainActor func testNewsTipShowsOnTheSecondVisit() throws {
        AuditFixture.prepareDevice(for: self)
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "the tab bar flow is the iPhone's")
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        let app = launch(["-FootnoteResetGuide", "-FootnoteResetTips", "-language", "en"], bundle: fixture)
        XCTAssertTrue(identified("welcome", in: app).waitForExistence(timeout: 10))
        app.buttons["welcome-start"].tap()

        let news = app.tabBars.buttons["Filings"]
        let mine = app.tabBars.buttons["My companies"]
        let tip = text("Filter by filing type", in: app)
        news.tap()
        XCTAssertTrue(identified("news-page", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(tip.waitForExistence(timeout: 3), "the tip showed on the first visit")

        mine.tap()
        news.tap()
        XCTAssertTrue(tip.waitForExistence(timeout: 5), "the tip did not show on the second visit")
    }
}

private extension XCUIElement {
    /// Waits for the element's label, for an adjustable element that updates in place.
    func waitForLabel(_ label: String, timeout: TimeInterval = 3) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", label), object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
