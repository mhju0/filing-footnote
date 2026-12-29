import XCTest

/// Roadmap Q1: the core flow end to end by taps alone, on iPhone (tabs) and iPad (split
/// view), in Korean then English: company → filing and its original → the annual report →
/// figure and earlier years → compare with
/// another company (refused, then the margin with its caveat) → the
/// glossary → switch the language. Runs on the glossary copy of the FootnoteKit fixture.
final class CoreFlowUITests: XCTestCase {
    private static let samsung = "dart:00126380"
    private static let apple = "sec:0000320193"
    private static let annual = "dart:20260310000123"
    private static let dividend = "dart:20261029800101"

    @MainActor func testCoreFlowKorean() throws { try coreFlow(.ko) }
    @MainActor func testCoreFlowEnglish() throws { try coreFlow(.en) }

    @MainActor func testBrowseFilingsMovesVoiceOverToTheQuarter() async throws {
        guard #available(iOS 27.0, *) else { throw XCTSkip("Requires the VoiceOver testing service.") }
        AuditFixture.prepareDevice(portrait: true, for: self)
        let voiceOver = XCUIDevice.shared.voiceOverService
        let wasEnabled = voiceOver.isEnabled
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        if !wasEnabled { try voiceOver.enable() }
        defer { if !wasEnabled && voiceOver.isEnabled { try? voiceOver.disable() } }
        let app = AuditFixture.launch("company=\(Self.samsung)", language: "en",
                                      bundle: try AuditFixture.glossaryBundle(for: self),
                                      arguments: isPad ? ["-FootnoteScroll", "filings"] : [])
        let link = app.buttons["browse-filings"]
        if isPad {
            // A fresh iPad can report VoiceOver enabled before its speech service is ready.
            // A single tap would then activate the link instead of focusing it.
            guard link.wait(for: \.isHittable, toEqual: true, timeout: 10) else {
                return XCTFail("The company's All filings link did not come on screen")
            }
            let initial = try voiceOver.currentSpeech().utterance
            guard !initial.isEmpty else { return XCTFail("VoiceOver returned empty speech") }
            XCTContext.runActivity(named: "Before tap: \(initial), enabled=\(voiceOver.isEnabled)") { _ in }
            link.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        var speechTrail = [try voiceOver.currentSpeech().utterance]
        // VoiceOver can restore its previous position partway down this company.
        for forward in [false, true] {
            for _ in 0..<70 {
                if speechTrail.last?.contains("All ") == true { break }
                do {
                    let next = try (forward ? voiceOver.moveForward() : voiceOver.moveBackward()).utterance
                    speechTrail.append(next)
                } catch {
                    XCTContext.runActivity(named: "VoiceOver forward=\(forward) error=\(error)") { _ in }
                    break
                }
            }
            if speechTrail.last?.contains("All ") == true { break }
        }
        guard speechTrail.last?.contains("All ") == true else {
            return XCTFail("VoiceOver did not reach All filings link: \(speechTrail), enabled=\(voiceOver.isEnabled), \(link.debugDescription)")
        }
        link.doubleTap()
        let list = identified("company-filings-page", in: app)
        guard list.waitForExistence(timeout: 8) else {
            let heard = try voiceOver.currentSpeech().utterance
            return XCTFail("VoiceOver did not open All filings: \(heard). \(app.debugDescription)")
        }
        let quarter = list.descendants(matching: .any)["dart:20261116000111"].firstMatch
        guard quarter.wait(for: \.isHittable, toEqual: true, timeout: 5) else {
            let heard = try voiceOver.currentSpeech().utterance
            return XCTFail("VoiceOver after activation: \(heard). \(app.debugDescription)")
        }
        // The speech service can return only the first utterance fragment. The
        // filing title and start of its revenue distinguish this row from the summary.
        let expected = quarter.label.prefix(43).filter { $0.isLetter || $0.isNumber }.lowercased()
        XCTAssertFalse(expected.isEmpty)
        let deadline = ContinuousClock.now + .seconds(5)
        var speech = try voiceOver.currentSpeech().utterance
        func matches(_ speech: String) -> Bool {
            speech.filter { $0.isLetter || $0.isNumber }.lowercased().hasPrefix(expected)
        }
        while !matches(speech) && !speech.hasPrefix("Periodic reports") && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(200))
            speech = try voiceOver.currentSpeech().utterance
        }
        // Since simple5 (#128) the list opens with its Periodic reports heading, where VoiceOver
        // lands first (iOS 27.2 simulator, 2026-12-09); the quarter is the next element.
        if speech.hasPrefix("Periodic reports") { speech = try voiceOver.moveForward().utterance }
        XCTAssertTrue(matches(speech), "Expected \(quarter.label), heard \(speech)")
        XCTAssertFalse(identified("quarter-page", in: app).exists)
    }

    @MainActor func testCompanyMarketControlAndSearch() throws {
        // Landscape on iPad, like every other test here: the search field's dismiss button
        // differs in the portrait overlay, and the orientation was whatever the test before left.
        AuditFixture.prepareDevice(for: self)
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        let app = AuditFixture.launch("find", language: "en", bundle: fixture)
        let samsung = identified("company-\(Self.samsung)", in: app)
        let apple = identified("company-\(Self.apple)", in: app)
        XCTAssertTrue(samsung.waitForExistence(timeout: 10))
        XCTAssertTrue(samsung.label.hasPrefix("Samsung Electronics"), samsung.label)
        XCTAssertTrue(samsung.label.contains("005930"), samsung.label)
        XCTAssertFalse(apple.exists)

        app.buttons["US"].tap()
        XCTAssertTrue(apple.waitForExistence(timeout: 5))
        XCTAssertFalse(samsung.exists)
        XCTAssertTrue(apple.label.contains("AAPL"), apple.label)

        // The system search field (owner pick 2026-11-26); its clear button is the system's.
        let field = app.searchFields.firstMatch
        let clear = field.buttons.firstMatch
        field.tap()
        field.typeText("no match")
        XCTAssertTrue(identified("company-search-empty", in: app).waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertTrue(apple.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("005930")
        XCTAssertTrue(samsung.waitForExistence(timeout: 5))
        XCTAssertTrue(element("Companies", in: app).exists)
        samsung.tap()
        XCTAssertTrue(app.navigationBars["Samsung Electronics"].waitForExistence(timeout: 5))
    }

    /// D124: a search that finds a term but no company shows the term, not the "no matching
    /// companies" empty state above it. In portrait, where the keyboard took the field away on
    /// the 13-inch iPad and the iPad (A16).
    @MainActor func testSearchWithoutCompanyMatchesShowsNoEmptyState() throws {
        AuditFixture.prepareDevice(portrait: true, for: self)
        let app = AuditFixture.launch("find", language: "en", bundle: try AuditFixture.glossaryBundle(for: self))
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Dividend")
        XCTAssertTrue(identified("search-term-category_dividend", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(identified("company-search-empty", in: app).exists)
        XCTAssertFalse(element("Companies", in: app).exists)
    }

    @MainActor func testNoticeReceiptOpensTheMatchingOriginalReference() throws {
        let fixture = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "footnote", ofType: "sqlite"))
        let app = AuditFixture.launch("find", language: "en", bundle: fixture)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("20261113801115")
        let notice = identified("search-notice-dart:20261113801115", in: app)
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        notice.tap()
        XCTAssertTrue(app.navigationBars["Notices"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("20261113801115", in: app).exists)
    }

    /// iPad portrait opens 찾기 with its company list over the detail; choosing a company opens
    /// its page over the newest filing, and choosing a filing closes the columns over it.
    @MainActor func testPortraitOpensWithCompanyList() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("The split view is iPad only.") }
        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .landscapeLeft }
        let app = AuditFixture.launch("find", language: "en", bundle: try AuditFixture.glossaryBundle(for: self))
        let samsung = identified("company-\(Self.samsung)", in: app)
        XCTAssertTrue(samsung.waitForExistence(timeout: 10))
        XCTAssertTrue(samsung.isHittable)
        samsung.tap()
        XCTAssertTrue(identified("company-page", in: app).waitForExistence(timeout: 5))
        tapRevealed(app.buttons["browse-filings"], in: app)
        let page = identified("company-filings-page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        XCTAssertTrue(identified("dart:20261116000111", in: app).isHittable)

        let annualRow = identified(Self.annual, in: app)
        reveal(annualRow, in: app, column: page)
        annualRow.tap()
        XCTAssertTrue(identified("annual-page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
    }

    /// 내 회사 starts empty and points to 찾기, where a company can be found and added.
    @MainActor func testMineStartsEmptyAndPointsToFind() throws {
        let app = AuditFixture.launch("mine", language: "en", bundle: try AuditFixture.glossaryBundle(for: self))
        XCTAssertTrue(identified("mine-empty", in: app).waitForExistence(timeout: 10))
        let find = app.buttons["find-companies"]
        XCTAssertTrue(find.isHittable)
        find.tap()
        XCTAssertTrue(identified("company-\(Self.samsung)", in: app).waitForExistence(timeout: 5))
    }

    @MainActor func testPortraitSearchOpensTheSelectedFiling() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("The split view is iPad only.") }
        XCUIDevice.shared.orientation = .portrait
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .landscapeLeft }
        let app = AuditFixture.launch("find", language: "en", bundle: try AuditFixture.glossaryBundle(for: self),
                                      arguments: ["-FootnoteSearch", "삼성 배당"])
        let result = identified("search-filing-\(Self.dividend)", in: app)
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(result.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["open-original"].isHittable)
        XCTAssertTrue(app.buttons["share-citation"].isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Dividend source on iPad portrait"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    /// D138: a filing outside the 12-month window is listed under 이전 공시 and opens.
    @MainActor func testEarlierFilingOpensFromTheFullList() throws {
        continueAfterFailure = false
        AuditFixture.prepareDevice(for: self)
        let bundle = try AuditFixture.edited(for: self,
            "UPDATE filings SET filed_on = '2025-11-17' WHERE id = '\(Self.dividend)'")
        let app = AuditFixture.launch("company=\(Self.samsung)", language: "ko", bundle: bundle)
        let page = identified("company-page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        tapRevealed(app.buttons["browse-filings"], in: app, column: page)
        let list = identified("company-filings-page", in: app)
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        let row = identified(Self.dividend, in: app)
        reveal(row, in: app, column: list)
        XCTAssertTrue(identified("earlier-filings", in: app).exists)
        XCTAssertLessThan(identified("earlier-filings", in: app).frame.minY, row.frame.minY)
        row.tap()
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 5))
    }

    /// D138: the 이전 공시 section in light, dark and the largest accessibility size. Set
    /// `TEST_RUNNER_FOOTNOTE_EARLIER_SHOTS=<folder>` to save each as a PNG for review.
    @MainActor func testEarlierSectionLight() throws { try earlierSection("light") }
    @MainActor func testEarlierSectionDark() throws { try earlierSection("dark", dark: true) }
    @MainActor func testEarlierSectionAccessibilitySize() throws {
        try earlierSection("ax", size: "UICTContentSizeCategoryAccessibilityXXXL")
    }

    @MainActor private func earlierSection(_ name: String, dark: Bool = false, size: String? = nil) throws {
        continueAfterFailure = false
        AuditFixture.prepareDevice(dark: dark, for: self)
        // One filing and one notice outside the 12-month window, so both earlier rows show.
        let bundle = try AuditFixture.edited(for: self, """
            UPDATE filings SET filed_on = '2025-11-17' WHERE id = '\(Self.dividend)';
            UPDATE notices SET filed_on = '2025-10-01' WHERE id = (SELECT id FROM notices
              WHERE company_id = '\(Self.samsung)' ORDER BY filed_on, id LIMIT 1);
            """)
        // The notices launch opens the full list with its notices sheet over it; closing the
        // sheet leaves the list. Through the company page, the largest size on the iPad kept
        // 「N건 모두 보기」 out of reach (2026-12-10).
        let app = AuditFixture.launch("notices=\(Self.samsung)", language: "ko", size: size, bundle: bundle, dark: dark)
        let close = app.buttons["닫기"]
        let ready = { close.waitForExistence(timeout: 10) }
        XCTAssertTrue(ready())
        AuditFixture.relaunchUntilAppearance(dark: dark, app, ready: ready)
        close.tap()
        let list = identified("company-filings-page", in: app)
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        // At the largest size the landscape iPad needs more than one reveal's eight drags.
        let notices = app.buttons["earlier-notices"]
        for _ in 0..<3 where !(notices.exists && notices.isHittable) { reveal(notices, in: app, column: list) }
        XCTAssertTrue(notices.isHittable)
        let header = identified("earlier-filings", in: app)
        if !header.exists { app.reveal(header, column: list, up: false) }
        XCTAssertTrue(header.exists)
        AuditFixture.checkAppearance(dark: dark, "earlier \(name)")
        guard let folder = ProcessInfo.processInfo.environment["FOOTNOTE_EARLIER_SHOTS"] else { return }
        let window = app.windows.firstMatch.frame
        if let image = AccessibilityAuditUITests.upright(XCUIScreen.main.screenshot(), window: window),
           let data = UIImage(cgImage: image).pngData() {
            let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(idiom)-earlier-\(name).png"))
        }
    }

    /// D138: notices filed before the oldest listed filing open from 이전 안내 공시.
    @MainActor func testEarlierNoticesOpenFromTheFullList() throws {
        continueAfterFailure = false
        AuditFixture.prepareDevice(for: self)
        let app = AuditFixture.launch("company=\(Self.samsung)", language: "en",
                                      bundle: try AuditFixture.glossaryBundle(for: self))
        let page = identified("company-page", in: app)
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        tapRevealed(app.buttons["browse-filings"], in: app, column: page)
        let list = identified("company-filings-page", in: app)
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        let earlier = app.buttons["earlier-notices"]
        reveal(earlier, in: app, column: list)
        let bar = app.tabBars.firstMatch
        if bar.exists && earlier.frame.maxY > bar.frame.minY {
            app.scroll(up: true, toward: earlier, column: list)
        }
        XCTAssertTrue(earlier.isHittable, earlier.debugDescription)
        if bar.exists { XCTAssertLessThanOrEqual(earlier.frame.maxY, bar.frame.minY) }
        earlier.tap()
        let intro = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", ".*7.before.*")).firstMatch
        XCTAssertTrue(intro.waitForExistence(timeout: 5), app.debugDescription)
    }

    enum Lang { case ko, en }

    @MainActor private func coreFlow(_ lang: Lang) throws {
        continueAfterFailure = false
        AuditFixture.prepareDevice(for: self)
        let ko = lang == .ko
        let app = AuditFixture.launch("find", language: ko ? "ko" : "en", bundle: try AuditFixture.glossaryBundle(for: self))

        // Company: the companies list on iPhone, the sidebar on iPad.
        let company = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", ko ? "삼성전자" : "Samsung Electronics"))
            .firstMatch
        XCTAssertTrue(company.waitForExistence(timeout: 10))
        company.tap()

        // An event filing, its sentences and its original. On the iPad the company page is
        // the content column; the row is below its first screen.
        tapRevealed(app.buttons["browse-filings"], in: app, column: identified("company-page", in: app))
        XCTAssertTrue(identified("company-filings-page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(identified("dart:20261116000111", in: app).isHittable)
        let filingRow = identified(Self.dividend, in: app)
        reveal(filingRow, in: app, column: identified("company-filings-page", in: app))
        filingRow.tap()
        XCTAssertTrue(identified("filing-page", in: app).waitForExistence(timeout: 5))
        let original = app.buttons["open-original"]
        reveal(original, in: app)
        XCTAssertTrue(original.isHittable)
        XCTAssertGreaterThanOrEqual(original.frame.height, 44)
        XCTAssertTrue(original.label.contains(ko ? "DART 원문" : "DART original"), original.label)
        goBack(from: "filing-page", in: app)

        // The annual report, then a figure and its earlier years.
        let annualRow = identified(Self.annual, in: app)
        revealUpward(annualRow, in: app, column: identified("company-filings-page", in: app))
        annualRow.tap()
        XCTAssertTrue(identified("annual-page", in: app).waitForExistence(timeout: 5))
        let revenue = app.buttons["figure-revenue"]
        reveal(revenue, in: app)
        revenue.tap()
        XCTAssertTrue(identified("figure-page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(element(ko ? "퍼센트 증가" : "percent from the year before", in: app).exists)
        let prior = element(ko ? "2024 회계연도" : "FY2024", in: app)
        reveal(prior, in: app)
        XCTAssertTrue(prior.exists)

        // Compare with another company: growth is refused (Apple has one year in the
        // fixture), the margin is possible instead and carries the caveat.
        tapRevealed(app.buttons["compare-company"], in: app)
        XCTAssertTrue(identified("peer-picker", in: app).waitForExistence(timeout: 5))
        tapRevealed(identified("peer-\(Self.apple)", in: app), in: app)
        XCTAssertTrue(identified("refusal-missing_period", in: app).waitForExistence(timeout: 5))
        tapRevealed(identified("instead-0", in: app), in: app)
        XCTAssertTrue(identified("rate-\(Self.samsung)", in: app).waitForExistence(timeout: 5))
        let caveat = identified("caveat", in: app)
        reveal(caveat, in: app)
        XCTAssertTrue(caveat.label.contains("K-IFRS, US GAAP"), caveat.label)
        // The margin has no calculation screen.
        XCTAssertFalse(app.buttons["see-calculation"].exists)
        goBack(from: "company-compare-page", in: app)

        // The glossary entry for the figure.
        XCTAssertTrue(identified("figure-page", in: app).waitForExistence(timeout: 5))
        tapRevealed(app.buttons["more-in-glossary"], in: app)
        XCTAssertTrue(identified("glossary-page", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(identified("glossary-metric_revenue", in: app).isSelected)

        // One tap switches the language. The launch above pins it with `-language` (the
        // argument wins over what the app saves), so the figure is opened again without it
        // and switched there and back.
        app.terminate()
        let free = AuditFixture.launch("figure=\(Self.samsung)|revenue|2025", language: nil,
                                       bundle: try AuditFixture.glossaryBundle(for: self))
        let toEnglish = free.buttons["Switch to English"]
        let toKorean = free.buttons["한국어로 보기"]
        XCTAssertTrue(toEnglish.waitForExistence(timeout: 10) || toKorean.exists)
        let startsKorean = toEnglish.exists
        // A navigation-bar item: iOS sizes its glass capsule and touch area itself (the
        // reported frame is the 36-point content), so this checks it can be tapped; the
        // audit's hit-region check covers its size.
        let first = startsKorean ? toEnglish : toKorean
        XCTAssertTrue(first.isHittable)
        XCTAssertGreaterThanOrEqual(first.frame.width, 44)
        for round in 0..<2 {
            let isKorean = startsKorean == (round == 0)
            (isKorean ? toEnglish : toKorean).tap()
            XCTAssertTrue((isKorean ? toKorean : toEnglish).waitForExistence(timeout: 5))
            XCTAssertTrue(element(isKorean ? "Revenue" : "매출", in: free).waitForExistence(timeout: 5))
        }
    }

    // MARK: - Helpers

    @MainActor private func element(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor private func identified(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, column: XCUIElement? = nil) {
        app.reveal(element, column: column)
    }

    @MainActor private func revealUpward(_ element: XCUIElement, in app: XCUIApplication, column: XCUIElement? = nil) {
        app.reveal(element, column: column, up: false)
    }

    @MainActor private func tapRevealed(_ element: XCUIElement, in app: XCUIApplication, column: XCUIElement? = nil) {
        reveal(element, in: app, column: column)
        XCTAssertTrue(element.isHittable, element.debugDescription)
        element.tap()
    }

    /// The back button of the navigation bar over `page`. iPad's split view picks the next
    /// filing from the content column instead, so a filing page needs no back there.
    @MainActor private func goBack(from page: String, in app: XCUIApplication) {
        if UIDevice.current.userInterfaceIdiom == .pad && (page == "filing-page" || page == "annual-page") { return }
        let backs = app.navigationBars.buttons.matching(identifier: "BackButton")
        XCTAssertTrue(backs.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        // On the iPad each column has its own back button: take the one above the page.
        let screen = identified(page, in: app).frame
        let back = backs.allElementsBoundByIndex.first {
            $0.frame.minX >= screen.minX - 1 && $0.frame.minX < screen.maxX
        } ?? backs.firstMatch
        back.tap()
        XCTAssertTrue(identified(page, in: app).waitForNonExistence(timeout: 5), page)
    }
}
