import XCTest

/// Roadmap I7: the filing page, the annual page and the source action, on the FootnoteKit
/// fixture. The fixture's summary rows are test data, so the summary layout is checked here
/// and never with the real bundle.
final class FilingPagesUITests: XCTestCase {
    private static let samsung = "dart:00126380"
    private static let disposal = "dart:20261029000539"
    private static let purchase = "dart:20260821000616"
    private static let annual = "dart:20260310000123"

    @MainActor private func launch(_ route: String, language: String = "ko") throws -> XCUIApplication {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-FootnoteBundle", fixture, "-FootnoteOpen", route, "-language", language,
                               "-FootnoteSkipGuideAndTips"]
        app.launch()
        return app
    }

    /// An element whose accessibility label contains `text` (a row reads as one element).
    @MainActor private func element(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Scrolls the page up until `element` exists and is on screen, at most eight times.
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        app.reveal(element)
    }

    @MainActor func testEventFilingShowsNumbersInReviewStateAndOpensTheOriginal() throws {
        let app = try launch("filing=\(Self.samsung)|\(Self.disposal)")
        XCTAssertTrue(app.descendants(matching: .any)["filing-page"].waitForExistence(timeout: 10))
        let original = app.buttons["open-original"]
        XCTAssertTrue(original.isHittable)
        XCTAssertGreaterThanOrEqual(original.frame.height, 44)

        original.tap()
        // The in-app Safari view (SFSafariViewController) covers the page.
        let safari = app.otherElements["TopBrowserBar"].firstMatch
        let done = app.buttons["Done"].firstMatch
        let shown = safari.waitForExistence(timeout: 10) || done.waitForExistence(timeout: 5)
        XCTAssertTrue(shown, "the original did not open in the in-app Safari view")
        let close = app.buttons.matching(NSPredicate(format: "label IN %@", ["Done", "완료", "Close", "닫기"])).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(element("공시의 숫자", in: app).exists)
        XCTAssertTrue(element("처분 주식 수, 4,690주", in: app).exists)
        // An amount shows shortened; VoiceOver reads the exact value, and a tap shows it.
        let amount = element("처분 금액, 11억 3,498만원", in: app)
        reveal(amount, in: app)
        XCTAssertTrue(amount.exists)
        XCTAssertTrue(app.staticTexts["11억원"].exists)
        XCTAssertFalse(app.staticTexts["정확한 값 11억 3,498만원"].exists)
        amount.tap()
        XCTAssertTrue(app.staticTexts["정확한 값 11억 3,498만원"].waitForExistence(timeout: 2))

        let review = element("요약을 확인하고 있어요", in: app)
        reveal(review, in: app)
        XCTAssertTrue(review.isHittable)
        let details = app.descendants(matching: .any)["source-details"].firstMatch
        let receipt = element("접수번호, 20261029000539", in: app)
        XCTAssertFalse(receipt.exists)
        reveal(details, in: app)
        details.tap()
        reveal(receipt, in: app)
        XCTAssertTrue(receipt.exists)
    }

    @MainActor func testApprovedSummaryShowsWithTheHowWrittenNote() throws {
        let app = try launch("filing=\(Self.samsung)|\(Self.purchase)")
        XCTAssertTrue(app.descendants(matching: .any)["filing-page"].waitForExistence(timeout: 10))
        // `.firstMatch`: on the iPad the disclosure lists its label as a button inside the
        // `source-sentence` button, both with the sentence (2026-12-09 UI hierarchy).
        let sentence = app.buttons["회사는 이 공시를 제출했다고 밝혔어요"].firstMatch
        reveal(sentence, in: app)
        XCTAssertTrue(sentence.exists)
        XCTAssertFalse(element("요약을 확인하고 있어요", in: app).exists)
        let note = element("운영자가 승인한 문장이에요.", in: app)
        reveal(note, in: app)
        XCTAssertTrue(note.exists)

        // D130: the link after the note opens 앱 정보 at its four steps.
        let link = app.buttons["how-written-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        reveal(link, in: app)
        link.tap()
        XCTAssertTrue(app.descendants(matching: .any)["about-page"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("모델이 초안을 써요", in: app).exists)
        app.buttons["about-close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["about-page"].waitForNonExistence(timeout: 5))
    }

    /// D101: the source sentence stays closed until its disclosure is opened; a line without
    /// a source row has no disclosure.
    @MainActor func testSourceSentenceOpensOnDemand() throws {
        let app = try launch("filing=\(Self.samsung)|\(Self.purchase)")
        XCTAssertTrue(app.descendants(matching: .any)["filing-page"].waitForExistence(timeout: 10))
        let excerpt = element("이사회는 자기주식 취득을 결의하였습니다.", in: app)
        XCTAssertFalse(excerpt.exists)
        // One toggle per sourced line; the third line has no source row.
        let toggles = app.buttons.matching(identifier: "source-sentence")
        reveal(toggles.firstMatch, in: app)
        XCTAssertEqual(toggles.count, 2)
        toggles.element(boundBy: 0).tap()
        XCTAssertTrue(excerpt.waitForExistence(timeout: 5))
        XCTAssertTrue(element("한국어 원문", in: app).exists)
        XCTAssertFalse(element("취득 목적 : 임직원 주식보상", in: app).exists)
        // D129: the sentence is the target, and one header control opens or closes them all.
        XCTAssertEqual(toggles.element(boundBy: 0).label, "회사는 이 공시를 제출했다고 밝혔어요")
        let all = app.buttons["sources-toggle"]
        if !all.isHittable { app.swipeDown() }
        XCTAssertTrue(all.isHittable)
        all.tap()
        XCTAssertTrue(element("취득 목적 : 임직원 주식보상", in: app).waitForExistence(timeout: 5))
        all.tap()
        XCTAssertFalse(excerpt.waitForExistence(timeout: 2))
    }

    @MainActor func testAnnualPageShowsTwoYearsAndOpensAFigure() throws {
        let app = try launch("filing=\(Self.samsung)|\(Self.annual)", language: "en")
        XCTAssertTrue(app.descendants(matching: .any)["annual-page"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["The company said it filed this report."].exists)
        let revenue = app.buttons["figure-revenue"]
        reveal(revenue, in: app)
        XCTAssertTrue(revenue.label.contains("increased 16.20 percent from the year before"), revenue.label)
        revenue.tap()
        XCTAssertTrue(app.descendants(matching: .any)["figure-page"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("16.20% up", in: app).exists)
    }
}
