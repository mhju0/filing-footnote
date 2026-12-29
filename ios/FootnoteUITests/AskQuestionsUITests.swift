import XCTest

/// D99, D137: "Ask about this company" on the FootnoteKit fixture. One of the five questions
/// on the company page opens its answer; the answer's figures carry exact amounts and open
/// their filing; a typed buy or next-quarter question is deflected to what the filings say.
final class AskQuestionsUITests: XCTestCase {
    private static let samsung = "dart:00126380"
    private static let apple = "sec:0000320193"
    private static let samsungQuarter = "dart:20261116000111"
    private static let samsungAnnual = "dart:20260310000123"
    private static let samsungOutlook = "dart:20261029800102"
    private static let samsungDividend = "dart:20261029800101"

    @MainActor private func launch(_ route: String, language: String, arguments: [String] = []) throws
        -> XCUIApplication
    {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-FootnoteBundle", fixture, "-FootnoteOpen", route, "-language", language,
                               "-FootnoteSkipGuideAndTips"] + arguments
        app.launch()
        return app
    }

    @MainActor private func identified(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, column: XCUIElement? = nil) {
        app.reveal(element, column: column)
    }

    @MainActor func testQuestionOpensItsAnswerAndTheSourceFiling() throws {
        let app = try launch("company=\(Self.samsung)", language: "ko")
        let question = identified("ask-revenue", in: app)
        // The summary card sits above the questions; a list creates a row only near the screen.
        reveal(question, in: app, column: identified("company-page", in: app))
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        XCTAssertEqual(question.label, "매출은 얼마예요?")
        // Every question is a full-size target.
        for intent in ["fundamentals", "recent_trend", "profit_or_loss", "revenue", "outlook"] {
            let frame = identified("ask-\(intent)", in: app).frame
            XCTAssertGreaterThanOrEqual(frame.height, 44, intent)
            XCTAssertGreaterThanOrEqual(frame.width, 44, intent)
        }
        // The buy and next-quarter questions are no longer offered.
        XCTAssertFalse(identified("ask-should_buy", in: app).exists)
        XCTAssertFalse(identified("ask-next_quarter_revenue", in: app).exists)
        question.tap()

        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["회사는 최근 분기 매출이 작년 같은 분기보다 늘었다고 보고했어요."].exists)
        let revenue = identified("answer-quarter-revenue", in: app)
        XCTAssertTrue(revenue.exists)
        // VoiceOver reads the exact amount and the change in words.
        XCTAssertTrue(revenue.label.hasPrefix("매출, 86조 617억 4,700만원"), revenue.label)
        XCTAssertTrue(revenue.label.contains("8.80퍼센트 증가"), revenue.label)
        XCTAssertTrue(identified("answer-year-revenue", in: app).exists)

        let source = identified("answer-source-\(Self.samsungQuarter)", in: app)
        reveal(source, in: app)
        source.tap()
        XCTAssertTrue(identified("quarter-page", in: app).waitForExistence(timeout: 5))
    }

    @MainActor func testBuyingIsDeflectedToQuestionsTheFilingsAnswer() throws {
        let app = try launch("ask=\(Self.samsung)|should_buy", language: "en")
        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 5))
        let statements = identified("answer-statements", in: app)
        XCTAssertTrue(statements.label.contains("This app doesn't tell you to buy or sell shares."), statements.label)
        // No figure answers the buy question.
        XCTAssertFalse(identified("answer-quarter-revenue", in: app).exists)

        let related = identified("related-fundamentals", in: app)
        reveal(related, in: app)
        XCTAssertEqual(related.label, "What does it do?")
        related.tap()
        XCTAssertTrue(app.staticTexts["The business, in the company's words"].waitForExistence(timeout: 5))
        XCTAssertTrue(identified("answer-source-\(Self.samsungAnnual)", in: app).exists)
    }

    @MainActor func testNextQuarterPointsToTheCompanysOutlook() throws {
        let app = try launch("ask=\(Self.samsung)|next_quarter_revenue", language: "ko")
        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(identified("answer-statements", in: app).label.contains("앞으로의 매출은 추정하지 않아요"))
        let outlook = identified("answer-outlook", in: app)
        XCTAssertTrue(outlook.exists)
        outlook.tap()
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 5))
    }

    @MainActor func testOutlookShowsTheCompanysOwnFilingWithItsDate() throws {
        let app = try launch("ask=\(Self.samsung)|outlook", language: "ko")
        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(identified("answer-statements", in: app).label.contains("회사가 직접 낸 전망 공시가 있어요"))
        XCTAssertTrue(app.staticTexts["회사가 2026년 10월 29일 공시에서 밝혔어요"].exists)
        let source = identified("answer-source-\(Self.samsungOutlook)", in: app)
        reveal(source, in: app)
        source.tap()
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 5))
    }

    @MainActor func testOutlookWithoutAFilingSaysSo() throws {
        let app = try launch("ask=\(Self.apple)|outlook", language: "en")
        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(identified("answer-statements", in: app).label
            .contains("The app has no outlook filing from this company."))
    }

    /// A typed buy question still gets the no-advice answer, though its chip is gone. In portrait,
    /// where the keyboard took the field away on the 13-inch iPad and the iPad (A16).
    @MainActor func testTypedBuyQuestionGetsTheNoAdviceAnswer() throws {
        AuditFixture.prepareDevice(portrait: true, for: self)
        let app = try launch("company=\(Self.samsung)", language: "en",
                             arguments: ["-FootnoteTypedQuestions", "stub", "-FootnoteScroll", "ask"])
        let field = identified("typed-question", in: app)
        reveal(field, in: app, column: identified("company-page", in: app))
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Should I buy this?\n")
        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(identified("answer-statements", in: app).label
            .contains("This app doesn't tell you to buy or sell shares."))
    }

    @MainActor func testMissingDataIsSaidNotShownAsZero() throws {
        // Apple's fixture has no annual summary and one annual year.
        let app = try launch("ask=\(Self.apple)|fundamentals", language: "en")
        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(identified("answer-statements", in: app).label
            .contains("The app doesn't have the company's own description of its business yet."))

        let trend = try launch("ask=\(Self.apple)|recent_trend", language: "en")
        XCTAssertTrue(identified("answer-page", in: trend).waitForExistence(timeout: 10))
        let year = identified("answer-year-revenue", in: trend)
        reveal(year, in: trend)
        XCTAssertTrue(year.label.contains("A year is missing"), year.label)
        XCTAssertTrue(trend.staticTexts[
            "The latest fiscal year's revenue can't be compared with the year before."].exists)
    }

    /// D108, with the stand-in router: a typed question opens the answer of the question it
    /// maps to, and one that fits none says so and leaves the questions. On iPad the
    /// answer opens in the detail column and its question is marked selected.
    @MainActor func testTypedQuestionOpensTheMatchingAnswer() throws {
        // In portrait the answer covers the questions.
        AuditFixture.prepareDevice(for: self)
        let app = try launch("company=\(Self.samsung)", language: "ko",
                             arguments: ["-FootnoteTypedQuestions", "stub", "-FootnoteScroll", "ask"])
        let field = identified("typed-question", in: app)
        reveal(field, in: app, column: identified("company-page", in: app))
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let submit = identified("typed-submit", in: app)
        XCTAssertFalse(submit.isEnabled, "nothing to ask yet")
        XCTAssertGreaterThanOrEqual(submit.frame.height, 44)

        field.tap()
        field.typeText("오늘 날씨 어때요?\n")
        let none = identified("typed-none", in: app)
        XCTAssertTrue(none.waitForExistence(timeout: 10))
        XCTAssertEqual(none.label, "이 질문에는 답할 수 없어요. 아래 질문 중에서 골라 주세요.")
        XCTAssertTrue(identified("ask-revenue", in: app).exists, "the questions stay")
        XCTAssertFalse(identified("answer-page", in: app).exists)

        field.tap()
        field.typeText(" 매출은요")
        XCTAssertFalse(none.exists, "editing the text clears the line")
        submit.tap()
        XCTAssertTrue(identified("answer-page", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["회사는 최근 분기 매출이 작년 같은 분기보다 늘었다고 보고했어요."].exists)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(identified("ask-revenue", in: app).isSelected)
        }
    }

    /// The model takes a moment. On the iPad its answer opens beside the page, also when the iPad
    /// was turned meanwhile. Once the reader has opened something else, it opens nowhere.
    @MainActor func testASlowAnswerOpensOnlyBesideItsPage() throws {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        AuditFixture.prepareDevice(portrait: isPad, for: self)
        let app = try launch("news", language: "en", arguments: ["-FootnoteTypedQuestions", "stub"])
        let samsung = identified("news-company-\(Self.samsung)", in: app)
        XCTAssertTrue(samsung.waitForExistence(timeout: 10))
        samsung.tap()
        let page = identified("company-page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        let answer = identified("answer-page", in: app)
        let back = app.navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        if isPad {
            ask("slow revenue", in: app)
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(answer.waitForExistence(timeout: 15))
            XCTAssertTrue(back.isHittable, "the answer closed the page it was asked on")

            let dividend = identified(Self.samsungDividend, in: app)
            let filing = identified("filing-page", in: app)
            app.reveal(dividend, column: page, up: false)
            dividend.tap()
            XCTAssertTrue(filing.waitForExistence(timeout: 5))
            // The same filing again: a choice, although every column still shows the same page.
            let asked = ask(" slow outlook", in: app)
            app.reveal(dividend, column: page, up: false)
            dividend.tap()
            XCTAssertLessThan(Date().timeIntervalSince(asked), 12, "the answer came before the tap")
            XCTAssertFalse(answer.waitForExistence(timeout: 12), "an answer replaced the filing being read")
            XCTAssertTrue(filing.exists)
        }
        let asked = ask(" slow outlook", in: app)
        back.tap()
        identified("news-company-\(Self.apple)", in: app).tap()
        XCTAssertLessThan(Date().timeIntervalSince(asked), 12, "the answer came before the tap")
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertFalse(answer.waitForExistence(timeout: 12), "an answer about Samsung opened on Apple's page")
    }

    /// Asks a question and returns when: the stand-in answers a slow one twelve seconds later.
    @discardableResult
    @MainActor private func ask(_ text: String, in app: XCUIApplication) -> Date {
        let field = identified("typed-question", in: app)
        reveal(field, in: app, column: identified("company-page", in: app))
        field.tap()
        let asked = Date()
        field.typeText(text + "\n")
        XCTAssertEqual(identified("typed-submit", in: app).label, "Finding the question")
        return asked
    }

    /// Without the stand-in, a simulator or device whose model is off shows no field.
    @MainActor func testNoFieldWhenTypedQuestionsAreOff() throws {
        let app = try launch("company=\(Self.samsung)", language: "en",
                             arguments: ["-FootnoteTypedQuestions", "off", "-FootnoteScroll", "ask"])
        let question = identified("ask-revenue", in: app)
        reveal(question, in: app, column: identified("company-page", in: app))
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        XCTAssertFalse(identified("typed-question", in: app).exists)
    }
}
