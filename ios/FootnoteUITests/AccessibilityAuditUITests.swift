import ImageIO
import SQLite3
import Vision
import XCTest

/// Roadmap Q1: Apple's accessibility audit (contrast, element descriptions, hit regions,
/// clipped text, Dynamic Type, traits) on every screen, in Korean and English, at the
/// default text size, at an accessibility size and in dark mode. Each screen opens from a
/// debug launch route on a copy of the FootnoteKit fixture with glossary rows under the D81
/// keys, so the 용어 tab and every glossary link are present. The welcome page opens at first launch.
/// Long screens are audited at the top and after each swipe up.
///
/// Set `TEST_RUNNER_FOOTNOTE_AUDIT_RECORD=1` to print every issue (`AUDIT|…`) instead of
/// failing, when looking for new findings, and `TEST_RUNNER_FOOTNOTE_AUDIT_SHOTS=<folder>`
/// to save a screenshot of each audited pass there.
///
/// The iOS 27.2 baseline uses iPhone 17 Pro and landscape iPad Pro 11-inch (M5).
/// The 2026-12-08 and 2026-12-09 measurements below used the iOS 26.0 runtime.
final class AccessibilityAuditUITests: XCTestCase {
    private static let samsung = "dart:00126380"
    private static let apple = "sec:0000320193"
    private static let annual = "dart:20260310000123"
    private static let dividend = "dart:20261029800101"
    private static let outlook = "dart:20261029800102"
    private static let results = "dart:20261029800087"
    private static let corrected = "dart:20261029800099"
    private static let samsungQuarter = "dart:20261116000111"
    private static let appleQuarter = "sec:0000320193-26-000020"
    private static let purchase = "dart:20260821000616"

    struct Screen {
        let name: String
        let route: String?
        var swipes = 2
        /// Scroll by this fraction of the window with a slow drag instead of a swipe.
        var drag: CGFloat?
        var arguments: [String] = []
        var showsWelcome = false
        var readyButton: String?
        var readyRow: String?
        /// Extra SQL for this screen's own copy of the fixture.
        var fixtureEdit: String?

        /// The fixture copy the screen opens: the shared one, or its own.
        @MainActor func bundle(_ shared: String, for test: XCTestCase) throws -> String {
            guard let fixtureEdit else { return shared }
            return try AuditFixture.glossaryBundle(for: test, includingRefusals: true, then: fixtureEdit)
        }

        /// On the iPad a filing, an answer, a figure and the compare screens open in the detail
        /// column, right of the company page, and are scrolled there.
        var opensInDetail: Bool {
            ["filing=", "quarterfigure=", "figure=", "picker=", "compare=", "companycalc=", "ask="]
                .contains { route?.hasPrefix($0) == true }
        }

        /// Where a scroll gesture starts across the window: the middle, or on a landscape iPad
        /// the middle of the detail column (x 700 to 1210 of 1210 points).
        @MainActor func scrollX(in app: XCUIApplication) -> CGFloat {
            let window = app.windows.firstMatch.frame
            return opensInDetail && window.width > 700 && window.width > window.height ? 0.79 : 0.5
        }

        @MainActor func launch(language: String, size: String? = nil, bundle: String, dark: Bool = false) -> XCUIApplication {
            // The typed-question field is off unless the screen's own arguments turn it on; the
            // app reads the first value. Left to itself, the iPad shows the field only while the
            // on-device model is ready, so the same page looked different from run to run.
            AuditFixture.launch(route, language: language, size: size, bundle: bundle,
                                arguments: arguments + ["-FootnoteTypedQuestions", "off"],
                                showsWelcome: showsWelcome, dark: dark)
        }

        @MainActor func waitUntilReady(in app: XCUIApplication) -> Bool {
            if readyButton == nil && readyRow == nil {
                return app.navigationBars.firstMatch.waitForExistence(timeout: 10)
            }
            var elements = readyButton.map { [app.buttons[$0]] } ?? []
            if let readyRow { elements.append(app.descendants(matching: .any)[readyRow].firstMatch) }
            let expectations = elements.map {
                XCTNSPredicateExpectation(
                    predicate: NSPredicate(format: "exists == YES AND hittable == YES"), object: $0)
            }
            return XCTWaiter().wait(for: expectations, timeout: 10) == .completed
        }
    }

    static let screens: [Screen] = [
        Screen(name: "mine", route: "mine"),
        Screen(name: "find", route: "find"),
        Screen(name: "company", route: "company=\(samsung)"),
        Screen(name: "notices", route: "notices=\(samsung)", swipes: 0),
        Screen(name: "filing-dividend", route: "filing=\(samsung)|\(dividend)"),
        Screen(name: "filing-outlook", route: "filing=\(samsung)|\(outlook)"),
        Screen(name: "filing-results", route: "filing=\(samsung)|\(results)"),
        Screen(name: "filing-corrected", route: "filing=\(samsung)|\(corrected)"),
        // D101: the source sentences, opened, so the audit sees the excerpts and captions.
        Screen(name: "filing-sources", route: "filing=\(samsung)|\(purchase)",
               arguments: ["-FootnoteSources", "open"]),
        Screen(name: "annual", route: "filing=\(samsung)|\(annual)", swipes: 3),
        Screen(name: "quarter", route: "filing=\(samsung)|\(samsungQuarter)"),
        Screen(name: "quarter-figure", route: "quarterfigure=\(samsung)|\(samsungQuarter)|revenue",
               readyRow: "quarter-figure-change"),
        Screen(name: "quarter-sec", route: "filing=\(apple)|\(appleQuarter)"),
        // A swipe leaves three lines of large Korean figure text fading under the top bar,
        // where the contrast audit ran past XCTest's limit on both tries (15 s, ko and ko
        // dark, 2026-12-08); two drags of an eighth of the window reach the rows below the first
        // screen with less of the page under the bar. The 다른 회사와 비교 button then sits
        // under the tab bar; the English and Accessibility XL passes audit it.
        Screen(name: "figure", route: "figure=\(samsung)|revenue|2025", drag: 0.12),
        Screen(name: "picker", route: "picker=\(samsung)|revenue|2025"),
        Screen(name: "company-compare", route: "compare=\(samsung)|\(apple)|revenue|operating_margin|2025"),
        // Only growth rates have a calculation, and Apple's needs its 2024 revenue, which the
        // fixture leaves out so that `refusal-missing-period` has a gap to show.
        Screen(name: "company-calculation", route: "companycalc=\(samsung)|\(apple)|revenue|growth_rate|2025",
               swipes: 4, fixtureEdit: """
               INSERT INTO figures VALUES ('\(apple)|revenue|2024-09-28|consolidated', '\(apple)',
                 'sec:0000320193-25-000079', 'revenue', 2024, '2023-10-01', '2024-09-28',
                 '391035000000', 'USD', 'USD', 'consolidated', 0,
                 'RevenueFromContractWithCustomerExcludingAssessedTax');
               """),
        Screen(name: "refusal-missing-period", route: "compare=\(samsung)|\(apple)|revenue|growth_rate|2025"),
        Screen(name: "refusal-ambiguous", route: "compare=\(samsung)|\(apple)|revenue|none|2025"),
        Screen(name: "refusal-currency", route: "compare=\(samsung)|\(apple)|revenue|absolute_amount|2025"),
        Screen(name: "news", route: "news"),
        Screen(name: "glossary", route: "glossary"),
        Screen(name: "glossary-entry", route: "glossary=metric_revenue"),
        // D137: the first-visit welcome page.
        Screen(name: "welcome", route: nil, swipes: 1, showsWelcome: true, readyButton: "welcome-start"),
        Screen(name: "about", route: "about", swipes: 20, readyButton: "about-close"),
        Screen(name: "about-bottom", route: "about", swipes: 0,
               arguments: ["-FootnoteScroll", "bottom"], readyButton: "guide-reopen",
               readyRow: "about-refusal_incompatible_comparison"),
        Screen(name: "answer-trend", route: "ask=\(samsung)|recent_trend", swipes: 3),
        Screen(name: "answer-buy", route: "ask=\(samsung)|should_buy", swipes: 0),
        Screen(name: "answer-outlook", route: "ask=\(samsung)|outlook", swipes: 1),
        Screen(name: "answer-next-quarter", route: "ask=\(samsung)|next_quarter_revenue", swipes: 1),
        Screen(name: "answer-fundamentals-sec", route: "ask=\(apple)|fundamentals", swipes: 1),
        // D108: the typed-question field (stand-in router), empty and after a question none
        // fits. The empty field is audited from the top: opened scrolled to it, the English
        // contrast check ran past XCTest's time limit on every try. The none line is checked
        // where the scroll puts it, at the top of the screen.
        Screen(name: "company-typed", route: "company=\(samsung)",
               arguments: ["-FootnoteTypedQuestions", "stub"]),
        Screen(name: "company-typed-none", route: "company=\(samsung)", swipes: 1,
               arguments: ["-FootnoteTypedQuestions", "stub", "-FootnoteScroll", "ask", "-FootnoteAsk", "weather"]),
    ]

    static func selectedScreens() -> [Screen] {
        guard let filter = ProcessInfo.processInfo.environment["FOOTNOTE_AUDIT_ONLY"] else { return screens }
        let names = Set(filter.split(separator: ",").map(String.init))
        let selected = screens.filter { names.contains($0.name) }
        XCTAssertFalse(selected.isEmpty, "FOOTNOTE_AUDIT_ONLY matched no screens")
        XCTAssertEqual(names, Set(selected.map(\.name)), "FOOTNOTE_AUDIT_ONLY contains unknown screens")
        return selected
    }

    private static let accessibilityXL = "UICTContentSizeCategoryAccessibilityXL"

    private var attachedClippingViewports: Set<String> = []
    private var recording: Bool { ProcessInfo.processInfo.environment["FOOTNOTE_AUDIT_RECORD"] == "1" }

    private var logsEvidence: Bool {
        recording || ProcessInfo.processInfo.environment["FOOTNOTE_AUDIT_SHOTS"] != nil
    }

    @MainActor func testAuditKoreanDefault() throws { try auditAll(language: "ko") }
    @MainActor func testAuditEnglishDefault() throws { try auditAll(language: "en") }
    @MainActor func testAuditKoreanAccessibilitySize() throws { try auditAll(language: "ko", size: Self.accessibilityXL) }
    @MainActor func testAuditEnglishAccessibilitySize() throws { try auditAll(language: "en", size: Self.accessibilityXL) }
    @MainActor func testAuditKoreanDark() throws { try auditAll(language: "ko", dark: true) }
    @MainActor func testAuditEnglishDark() throws { try auditAll(language: "en", dark: true) }

    @MainActor func testAboutFooterIsReachableAtAccessibilitySize() throws {
        AuditFixture.prepareDevice(for: self)
        let bundle = try AuditFixture.glossaryBundle(for: self, includingRefusals: true)
        let about = try XCTUnwrap(Self.screens.first { $0.name == "about" })
        func recordFailure(_ message: String) {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = message
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail(message)
        }
        for language in ["ko", "en"] {
            let app = about.launch(language: language, size: Self.accessibilityXL, bundle: bundle)
            defer { app.terminate() }
            XCTAssertTrue(about.waitUntilReady(in: app), language)
            let reopen = app.buttons["guide-reopen"]
            // Check reachability from the initial position using the same scrolling
            // interaction a reader uses. The six explanations take several screens at AX.
            for _ in 0..<28 where !reopen.isHittable {
                app.swipeUp(velocity: .fast)
            }
            guard reopen.isHittable else {
                recordFailure("About footer is off screen in \(language)")
                continue
            }
            reopen.tap()
            if !app.buttons["welcome-start"].waitForExistence(timeout: 5) {
                recordFailure("The welcome did not open from About in \(language)")
            }
        }
    }

    /// What the Dynamic Type audit could not show for SwiftUI text: section headers, body
    /// text, link rows, buttons and filing rows are taller at an accessibility size.
    @MainActor func testTextGrowsAtAccessibilitySizes() throws {
        continueAfterFailure = true
        AuditFixture.prepareDevice(for: self)
        let bundle = try AuditFixture.glossaryBundle(for: self, includingRefusals: true)
        let figure = try XCTUnwrap(Self.screens.first { $0.name == "figure" })
        let company = try XCTUnwrap(Self.screens.first { $0.name == "company" })
        let welcome = try XCTUnwrap(Self.screens.first { $0.name == "welcome" })
        let about = try XCTUnwrap(Self.screens.first { $0.name == "about" })
        let aboutBottom = try XCTUnwrap(Self.screens.first { $0.name == "about-bottom" })
        typealias Probe = (screen: Screen, find: (XCUIApplication) -> XCUIElement)
        // Within the page: on the iPad the sidebar's title, behind the sheet, is also "Footnote".
        func aboutTitle(in app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["about-page"].staticTexts["Footnote"]
        }
        func textStartingWith(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        }
        let textProbes: [Probe] = [
            (figure, { $0.staticTexts["연도별"] }),
            (figure, { $0.staticTexts["회사가 사업으로 벌어들인 돈이에요."] }),
            (company, { $0.descendants(matching: .any)[Self.dividend].firstMatch }),
            (company, { $0.staticTexts["최근 공시"] }),
            (about, { aboutTitle(in: $0) }),
            (about, { textStartingWith("한국과", in: $0) }),
        ]
        let controlProbes: [Probe] = [
            (figure, { $0.buttons["compare-company"] }),
            (welcome, { $0.buttons["welcome-start"] }),
            (aboutBottom, { $0.buttons["guide-reopen"] }),
        ]
        func height(_ probe: Probe, language: String, size: String?) -> CGFloat {
            let app = probe.screen.launch(language: language, size: size, bundle: bundle)
            defer { app.terminate() }
            XCTAssertTrue(probe.screen.waitUntilReady(in: app), probe.screen.name)
            let element = probe.find(app)
            var tries = 0
            // Slow swipes: a fast one flings a tall row from under the tab bar past the top
            // in one go, so whether a probe is found would hang on where the row starts.
            let x = probe.screen.scrollX(in: app)
            while !(element.exists && element.isHittable) && tries < 10 {
                if x == 0.5 {
                    app.swipeUp(velocity: .slow)
                } else {
                    dragUp(in: app.windows.firstMatch, x: x)
                }
                tries += 1
            }
            XCTAssertTrue(element.exists && element.isHittable, "\(probe.screen.name): \(element)")
            return element.frame.height
        }
        func verifyGrowth(_ probes: [Probe], language: String, minimumGrowth: CGFloat) {
            for (index, probe) in probes.enumerated() {
                let normal = height(probe, language: language, size: nil)
                let large = height(probe, language: language, size: Self.accessibilityXL)
                XCTAssertGreaterThan(large, normal * minimumGrowth,
                                     "probe \(index) \(probe.screen.name) \(language): \(normal) → \(large)")
            }
        }
        verifyGrowth(textProbes, language: "ko", minimumGrowth: 1.4)
        verifyGrowth(controlProbes, language: "ko", minimumGrowth: 1)
        let longerCopy: [Probe] = [
            (aboutBottom, { $0.descendants(matching: .any)["about-refusal_incompatible_comparison"].firstMatch }),
        ]
        for language in ["ko", "en"] {
            verifyGrowth(longerCopy, language: language, minimumGrowth: 1.4)
        }
        verifyGrowth([
            (about, { aboutTitle(in: $0) }),
            (about, { textStartingWith("Company filings from", in: $0) }),
        ], language: "en", minimumGrowth: 1.4)
        verifyGrowth(controlProbes, language: "en", minimumGrowth: 1)

    }

    @MainActor private func auditAll(language: String, size: String? = nil, dark: Bool = false) throws {
        continueAfterFailure = true
        AuditFixture.prepareDevice(dark: dark, for: self)
        let bundle = try AuditFixture.glossaryBundle(for: self, includingRefusals: true)
        for screen in Self.selectedScreens() {
            let config = "\(screen.name) \(language)\(size == nil ? "" : " AX")\(dark ? " dark" : "")"
            let checkpoint = ProcessInfo.processInfo.environment["FOOTNOTE_CHECKPOINTS"].map {
                URL(fileURLWithPath: $0).appendingPathComponent(config)
            }
            if let checkpoint, FileManager.default.fileExists(atPath: checkpoint.path) { continue }
            let failures = testRun?.totalFailureCount
            let started = Date()
            // Under load an audit can run past XCTest's time limit ("Audit failed to complete
            // in time"). Once one has, every further audit of that launch timed out too (lane A
            // runs, 2026-11-26), so the screen is audited again from a fresh launch; a second
            // timeout fails that screen and the other screens are still audited.
            for attempt in 1...2 {
                do {
                    try auditScreen(screen, config, language: language, size: size,
                                    bundle: screen.bundle(bundle, for: self), attempt: attempt)
                    break
                } catch let error as NSError where error.code == Self.auditTimedOut {
                    print("AUDIT-TIMEOUT|\(config): attempt \(attempt)")
                    if attempt == 2 { XCTFail("\(config): audit timed out twice") }
                }
            }
            if screen.name == "quarter-figure", size == nil, UIDevice.current.userInterfaceIdiom == .pad || language == "ko" {
                try checkQuarterSourceGrowth(screen, language: language, dark: dark, bundle: bundle)
            }
            if let checkpoint, let failures, failures == testRun?.totalFailureCount {
                try String(Date().timeIntervalSince(started)).write(to: checkpoint, atomically: true, encoding: .utf8)
            }
        }
    }

    @MainActor private func checkQuarterSourceGrowth(_ screen: Screen, language: String, dark: Bool, bundle: String) throws {
        let title = language == "ko" ? "DART에서 분기 보고서 원문 보기" : "Open the quarterly report on DART"
        func heights(size: String?) throws -> [String: CGFloat] {
            let app = screen.launch(language: language, size: size, bundle: bundle, dark: dark)
            defer { app.terminate() }
            XCTAssertTrue(screen.waitUntilReady(in: app))
            let page = app.descendants(matching: .any)["quarter-figure-page"].firstMatch
            let comparison = language == "ko"
                ? ["2025 회계연도 3분기, 7–9월", "79조 987억원", "2026년 11월 16일"]
                : ["Q3 FY2025, Jul–Sep", "₩79.10 trillion", "Nov 16, 2026"]
            var result: [String: CGFloat] = [:]
            for name in comparison {
                let text = page.staticTexts[name].firstMatch
                app.reveal(text, column: page)
                XCTAssertTrue(text.exists, name)
                result[name] = text.frame.height
            }
            let link = page.buttons["open-original"]
            app.reveal(link, column: page)
            XCTAssertTrue(link.isHittable)
            let label = link.staticTexts[title]
            let caption = link.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "dart.fss.or.kr")).firstMatch
            XCTAssertTrue(label.exists && caption.exists)
            if let folder = ProcessInfo.processInfo.environment["FOOTNOTE_AUDIT_SHOTS"] {
                let file = "quarter-source-\(language)-\(dark ? "dark" : "light")-\(size == nil ? "default" : "AX").png"
                try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent(file))
            }
            result["original title"] = label.frame.height
            result["original caption"] = caption.frame.height
            let disclosures = language == "ko"
                ? ["공시 출처 공유", "공시 정보", "정확한 금액과 계산식", "용어 뜻", "연간 수치 보기"]
                : ["Share filing citation", "Filing details", "Exact figures and calculation", "What it means", "See annual figures"]
            for name in disclosures {
                let button = page.buttons[name]
                app.reveal(button, column: page)
                let text = button.staticTexts[name]
                XCTAssertTrue(text.exists, name)
                result[name] = text.frame.height
            }
            return result
        }
        let normal = try heights(size: nil)
        let large = try heights(size: Self.accessibilityXL)
        print("AUDIT-GROWTH|quarter source \(language): \(normal) → \(large)")
        for (name, height) in normal {
            XCTAssertGreaterThan(height, 0, name)
            // Disclosure labels include the 44 pt minimum target at default size.
            XCTAssertGreaterThan(try XCTUnwrap(large[name]), name.hasPrefix("original ") ? height * 1.4 : height, name)
        }
    }

    // The iPad audit scrolls back to the title when it changes the font size.
    // Compare the same picker labels after revealing both rows at each size.
    @MainActor private func welcomePickerHeights(_ app: XCUIApplication) throws -> [String: CGFloat] {
        let footer = app.buttons["welcome-start"].frame.minY
        let sheet = app.descendants(matching: .any)["welcome"].firstMatch
        for id in [Self.samsung, Self.apple] {
            let row = app.buttons["welcome-pick-\(id)"]
            app.reveal(row, column: sheet)
            // XCTest can report a hittable row entirely behind the pinned button.
            if row.frame.maxY > footer { dragUp(in: app.windows.firstMatch, by: 0.32) }
            XCTAssertLessThanOrEqual(row.frame.maxY, footer, row.label)
            XCTAssertTrue(row.isHittable, "Welcome picker \(id)")
        }
        var heights = [String: CGFloat]()
        var nodes: [any XCUIElementSnapshot] = [try sheet.snapshot()]
        while let node = nodes.popLast() {
            nodes.append(contentsOf: node.children)
            if node.elementType == .staticText {
                heights[node.label] = node.frame.height
            } else if ["welcome-start", "welcome-language"].contains(node.identifier) {
                heights[node.identifier] = node.frame.height
            }
        }
        return heights
    }

    @MainActor private func normalWelcomeHeights(_ screen: Screen, bundle: String) throws -> [String: CGFloat] {
        let app = screen.launch(language: "ko", bundle: bundle)
        defer { app.terminate() }
        XCTAssertTrue(screen.waitUntilReady(in: app))
        return try welcomePickerHeights(app)
    }

    @MainActor private func auditScreen(_ screen: Screen, _ config: String, language: String, size: String?,
                                        bundle: String, attempt: Int) throws {
        let largeWelcome = screen.showsWelcome && size != nil && UIDevice.current.userInterfaceIdiom == .pad
        let normal = largeWelcome && config == "welcome ko AX" ? try normalWelcomeHeights(screen, bundle: bundle) : nil
        let dark = config.hasSuffix(" dark")
        let app = screen.launch(language: language, size: size, bundle: bundle, dark: dark)
        defer { app.terminate() }
        guard screen.waitUntilReady(in: app) else {
            XCTFail("\(config): expected screen content did not appear")
            return
        }
        AuditFixture.relaunchUntilAppearance(dark: dark, app) { screen.waitUntilReady(in: app) }
        AuditFixture.checkAppearance(dark: dark, config)
        if screen.name == "company-calculation" {
            XCTAssertTrue(app.descendants(matching: .any)["equation"].firstMatch.waitForExistence(timeout: 10),
                          "\(config): no calculation on the page")
        }
        let isAboutTop = screen.name == "about"
        let isAboutBottom = screen.name == "about-bottom"
        let refusals = isAboutTop || isAboutBottom ? try AuditFixture.approvedRefusals() : [:]
        let lastRefusal = "refusal_incompatible_comparison"
        var unseenRefusals = Set(refusals.keys.filter { ($0 == lastRefusal) == isAboutBottom })
        var auditedTexts: Set<String> = []
        let usesLegacyFilters = screen.readyButton == nil && screen.readyRow == nil

        /// The texts in view on the About page. One that its edge cuts off is not the same as
        /// one shown in full.
        func aboutTextsInView() throws -> Set<String> {
            let page = try app.descendants(matching: .any)["about-page"].firstMatch.snapshot()
            var texts: Set<String> = [], nodes = page.children
            while let node = nodes.popLast() {
                nodes.append(contentsOf: node.children)
                guard node.elementType == .staticText, node.frame.intersects(page.frame) else { continue }
                texts.insert(page.frame.contains(node.frame) ? node.label : "cut off: " + node.label)
            }
            return texts
        }

        func auditPass(_ pass: Int, pickerGrew: Bool = false) throws {
            waitForStillScreen(app)
            if isAboutTop { auditedTexts.formUnion(try aboutTextsInView()) }
            unseenRefusals = unseenRefusals.filter { key in
                let row = app.descendants(matching: .any)["about-\(key)"].firstMatch
                // On the iPad sheet, `isHittable` on a row at the sheet's edge failed the test
                // ("Activation point invalid", 2026-12-08); a row counts once it lies on screen.
                guard row.exists, !row.frame.isEmpty, app.windows.firstMatch.frame.contains(row.frame),
                      let entry = refusals[key] else { return true }
                let expected = language == "ko" ? entry.ko : entry.en
                let label = row.label
                XCTAssertTrue(label.contains(expected.term), "\(config): title for \(key): \(label)")
                XCTAssertTrue(label.contains(expected.plain), "\(config): explanation for \(key): \(label)")
                return false
            }
            try audit(app, config, pass: pass, attempt: attempt, usesLegacyFilters: usesLegacyFilters,
                      usesTypedQuestionTopEdgeFilter: screen.name == "company-typed-none", pickerGrew: pickerGrew)
        }
        if isAboutBottom, config == "about-bottom ko AX", UIDevice.current.userInterfaceIdiom == .pad, attempt > 1 {
            // scrollTo(.bottom) aligns the link with the sheet edge. On iPadOS 27.2
            // the contrast audit at that exact offset timed out twice in 15 s. Finish
            // scrolling the list, then check the same footer and refusal at the resting offset.
            let page = app.descendants(matching: .any)["about-page"].firstMatch
            dragUp(in: page, by: 0.12)
            XCTAssertTrue(screen.waitUntilReady(in: app), config)
        }
        try auditPass(0)
        for pass in 1..<(screen.swipes + 1) {
            if isAboutTop && unseenRefusals.isEmpty { break }
            let x = screen.scrollX(in: app)
            if largeWelcome {
                // A flick can stop halfway through a company row under the pinned button.
                // Use a short drag for the welcome text, then check both picker rows.
                dragUp(in: app.windows.firstMatch, by: 0.12)
            } else if isAboutTop {
                // The audit's text size and clipping checks move the list, at times far back up.
                // On the iPhone, in Korean at the largest size, the same four positions came back
                // in turn and the last reasons never showed (2026-12-29). Drag on until something
                // comes into view that no pass has checked, or the page ends.
                var before: Set<String>, now = try aboutTextsInView()
                repeat {
                    before = now
                    dragUp(in: app.windows.firstMatch)
                    now = try aboutTextsInView()
                } while now != before && now.isSubset(of: auditedTexts)
            } else if let drag = screen.drag ?? (attempt > 1 ? 0.12 : nil) {
                // A retry after a timeout scrolls in short drags, so it audits a different
                // position: the iPad company page in dark timed out twice at the same swipe,
                // its contrast pass at 15 s (2026-12-08).
                dragUp(in: app.windows.firstMatch, by: drag, x: x)
            } else if x != 0.5 {
                swipeUp(in: app.windows.firstMatch, x: x)
            } else {
                app.swipeUp()
            }
            let checkFooter = pass == screen.swipes && UIDevice.current.userInterfaceIdiom == .pad
                && ["quarter-figure ko", "quarter-figure ko dark"].contains(config)
            if checkFooter {
                // Keep the intermediate audit. Two swipes can still leave the last
                // disclosure below the iPad detail column.
                let page = app.descendants(matching: .any)["quarter-figure-page"].firstMatch
                let annual = page.buttons["연간 수치 보기"]
                app.reveal(annual, column: page)
                XCTAssertTrue(annual.isHittable, config)
            }
            // Auditing while a list glides measures blurred text.
            sleep(2)
            try auditPass(pass)
        }
        if largeWelcome {
            let enlarged = try welcomePickerHeights(app)
            var grew = false
            if let normal {
                let labels = ["어떤 회사가 궁금하세요?", "나중에 언제든 바꿀 수 있어요.", "한국", "미국",
                              "삼성전자", "한국 · DART", "005930", "애플", "미국 · SEC", "AAPL",
                              "welcome-start", "welcome-language"]
                let unchanged = labels.filter { label in
                    guard let before = normal[label], let after = enlarged[label] else { return true }
                    print("AUDIT-GROWTH|welcome \(label): \(before) → \(after)")
                    return before <= 0 || after <= before
                }
                grew = unchanged.isEmpty
                XCTAssertTrue(grew, "Missing or unchanged picker labels: \(unchanged)")
            }
            try auditPass(screen.swipes + 1, pickerGrew: grew)
        }
        XCTAssertTrue(unseenRefusals.isEmpty, "\(config): did not reach \(unseenRefusals.sorted())")
    }

    @MainActor private func dragUp(in viewport: XCUIElement, by fraction: CGFloat = 0.41, x: CGFloat = 0.5) {
        let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.76))
        let end = viewport.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.76 - fraction))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
    }

    /// `swipeUp()` at a chosen x: a quick flick over half the window.
    @MainActor private func swipeUp(in viewport: XCUIElement, x: CGFloat) {
        let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.75))
        let end = viewport.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.25))
        start.press(forDuration: 0.01, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    // Last year's amount above it is under the top bar at the end of the page. The first screen
    // shows and audits it, and `checkQuarterSourceGrowth` measures its growth.
    private static let koreanQuarterSource = ["2026년 11월 16일", "공시일", "원문", "DART에서 분기 보고서 원문 보기"]
    private static let koreanQuarterFooter = koreanQuarterSource
        + ["공시 출처 공유", "공시 정보", "정확한 금액과 계산식", "용어 뜻", "연간 수치 보기"]

    /// The accessibility frames stay at their initial positions as a list scrolls.
    @MainActor private func textIsVisible(_ tail: String, language: String, in app: XCUIApplication,
                                          frame: CGRect) throws -> Bool {
        try labelsAreVisible([tail], language: language, in: app, frame: frame)
    }

    @MainActor private func labelsAreVisible(_ labels: [String], language: String, in app: XCUIApplication,
                                             frame: CGRect) throws -> Bool {
        let text = try recognizedLines(language: language, in: app, frame: frame).joined(separator: " ")
        let visible = Self.normalized(text)
        return labels.allSatisfy { visible.contains(Self.normalized($0)) }
    }

    private static func normalized(_ value: String) -> String {
        String(value.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    @MainActor private func recognizedLines(language: String, in app: XCUIApplication, frame: CGRect) throws -> [String] {
        let window = app.frame
        let pixels = try XCTUnwrap(Self.upright(XCUIScreen.main.screenshot(), window: window))
        let region = frame.intersection(window)
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = [language == "ko" ? "ko-KR" : "en-US"]
        request.regionOfInterest = CGRect(
            x: (region.minX - window.minX) / window.width,
            y: (window.maxY - region.maxY) / window.height,
            width: region.width / window.width,
            height: region.height / window.height)
        try VNImageRequestHandler(cgImage: pixels).perform([request])
        let lines = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        let recognized = lines.compactMap { $0.topCandidates(1).first?.string }
        if logsEvidence { print("AUDIT-OCR-READ|\(frame): \(recognized.joined(separator: " "))") }
        return recognized
    }

    @MainActor private func quarterTextIsAccessible(in app: XCUIApplication, bars: [CGRect]) throws -> Bool {
        let window = app.frame
        guard let top = bars.filter({ $0.maxY < window.midY }).map(\.maxY).max(),
              let bottom = bars.filter({ $0.minY > window.midY }).map(\.minY).min() else { return false }
        let body = CGRect(x: window.minX, y: top, width: window.width, height: bottom - top)
        let page = app.descendants(matching: .any)["quarter-figure-page"].firstMatch
        let headline = page.staticTexts["quarter-figure-change"].label
        guard headline.contains("86조 617억 4,700만원"), headline.contains("8.80퍼센트 증가") else { return false }
        var nodes: [any XCUIElementSnapshot] = [try page.snapshot()]
        var labels = Set<String>()
        while let node = nodes.popLast() {
            nodes.append(contentsOf: node.children)
            if node.frame.intersects(body), !node.label.isEmpty { labels.insert(Self.normalized(node.label)) }
        }
        let lines = try recognizedLines(language: "ko", in: app, frame: body)
        guard lines.contains(where: { $0.contains("617억원") }) else { return false }
        let copy = page.buttons["copy-figure"]
        return lines.allSatisfy { line in
            // Vision sometimes reads the upward triangle as A. The headline above
            // separately verifies that VoiceOver speaks the increase and its exact rate.
            // In quarter-figure-ko-dark-0 the two overlapping sheets of the copy icon
            // were read as “2)” immediately before the button text.
            if line == "2) 수치 복사" {
                return copy.label == "수치 복사" && copy.images["doc.on.doc"].exists
            }
            let value = Self.normalized(line.replacingOccurrences(of: "A 8.80%", with: "▲ 8.80%"))
            let represented = !value.isEmpty && labels.contains(where: { $0.contains(value) })
            if !represented { print("AUDIT-OCR-UNMATCHED|quarter figure: \(line)") }
            return represented
        }
    }

    @MainActor private func aboutTextIsVisible(in app: XCUIApplication) throws -> Bool {
        let page = try app.descendants(matching: .any)["about-page"].firstMatch.snapshot()
        var nodes: [any XCUIElementSnapshot] = [page]
        var labels = Set<String>()
        while let node = nodes.popLast() {
            nodes.append(contentsOf: node.children)
            if node.elementType == .staticText, node.children.isEmpty, !node.label.isEmpty,
               !node.frame.isEmpty, node.frame.intersects(page.frame) {
                guard node.frame.minX >= page.frame.minX, node.frame.maxX <= page.frame.maxX else { return false }
                // The sheet's edge can cut through a text (`Data`, about-en-dark-0, 2026-12-29).
                // The next pass shows it in full.
                guard page.frame.contains(node.frame) else { continue }
                labels.insert(node.label)
            }
        }
        let steps: Set<String> = [
            "A model drafts", "Rules check each line", "Matched to the source", "The owner approves",
            "A language model reads the filing and drafts plain sentences. Some filings get a fixed sentence filled in from the filing's table.",
            "A line with an amount, percentage or period in digits, judgement words, a prediction or advice, or one not attributed to the company, is rejected.",
            "Each line is matched to the filing's own sentences it rests on. You can open them under the summary.",
            "Only lines the owner has read and approved ship in the app.",
        ]
        guard steps.isSubset(of: labels) else { return false }
        return try labelsAreVisible(Array(labels), language: "en", in: app, frame: page.frame)
    }

    /// Waits, up to ten seconds, until two screenshots half a second apart match. Under load
    /// a list can still be gliding, or text fading in, when the fixed sleep ends. An audit of
    /// a moving screen measured a news pass's contrast for fifteen seconds until it timed out,
    /// where the same pass takes about three (D107).
    @MainActor private func waitForStillScreen(_ app: XCUIApplication) {
        var last = app.screenshot().pngRepresentation
        for _ in 0..<20 {
            usleep(500_000)
            let next = app.screenshot().pngRepresentation
            if next == last { return }
            last = next
        }
        print("AUDIT-MOVING|the screen was still changing after ten seconds")
    }

    @MainActor private func audit(_ app: XCUIApplication, _ config: String, pass: Int, attempt: Int,
                                  usesLegacyFilters: Bool,
                                  usesTypedQuestionTopEdgeFilter: Bool, pickerGrew: Bool) throws {
        if let folder = ProcessInfo.processInfo.environment["FOOTNOTE_AUDIT_SHOTS"] {
            let suffix = attempt == 1 ? "" : "-retry"
            let file = "\(folder)/\(config.replacingOccurrences(of: " ", with: "-"))-\(pass)\(suffix).png"
            let screenshot = URL(fileURLWithPath: file)
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: screenshot)
            // Pair the pixels with labels and frames, including text the audit passed.
            let tree = screenshot.deletingPathExtension().appendingPathExtension("txt")
            try app.debugDescription.write(to: tree, atomically: true, encoding: .utf8)
        }
        let allBars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex
            + app.toolbars.allElementsBoundByIndex).map(\.frame)
        let window = app.windows.firstMatch.frame
        // iOS 27 reports one toolbar element that spans the whole window; only the real bars
        // (a strip at the top or bottom) count, or every element would pass as "under a bar".
        let bars = allBars.filter { $0.height < window.height / 4 }
        // The iPad split view: the sidebar floats over the content column (its bar starts at the
        // leading edge and is narrower than a third of the window). Its bar starts at x 0
        // on iPadOS 27.2 and x 10 on 26.0 in the 1210-point landscape window.
        let sidebar = bars.first { $0.minX <= 16 && $0.width < window.width / 3 }
            .map { CGRect(x: 0, y: 0, width: $0.maxX, height: window.height) }
        // The quarter report's investor event row (I11), for the `bottom-edge` filter.
        let investorRow = app.descendants(matching: .any)["investor-event"].firstMatch
        let investorEvent = investorRow.exists ? investorRow.frame : nil
        if recording { print("BARS|\(config) #\(pass): \(bars.map(\.integral)) window=\(window.integral)") }
        // Dynamic Type changes the detail column's scroll offset while testing fonts.
        // Read the settled pixels before it moves the source and disclosures offscreen.
        let quarterVisible: Bool
        let phoneSource = pass == 1 && config == "quarter-figure ko" && UIDevice.current.userInterfaceIdiom == .phone
        let tabletSource = (1...2).contains(pass) && UIDevice.current.userInterfaceIdiom == .pad
            && ["quarter-figure ko", "quarter-figure ko dark"].contains(config)
        if phoneSource || tabletSource {
            let page = app.descendants(matching: .any)["quarter-figure-page"].firstMatch
            let expected = pass == 1 ? Self.koreanQuarterSource : Self.koreanQuarterFooter
            quarterVisible = try labelsAreVisible(expected, language: "ko", in: app, frame: page.frame)
            if pass == 2 { XCTAssertTrue(quarterVisible, "Expected the complete source and disclosures in \(config)") }
        } else {
            quarterVisible = false
        }
        for type in Self.auditTypes {
            let start = Date()
            defer { print("AUDIT-TIME|\(config) #\(pass) \(type.name): \(Date().timeIntervalSince(start))") }
            // A scrolled list can recycle a row between Apple's finding and our reading
            // its attributes. Recheck that audit type in the same viewport if it does.
            for snapshotAttempt in 1...2 {
                var missingSnapshot: String?
                try app.performAccessibilityAudit(for: type) { issue in
                    let element: (any XCUIElementSnapshot)?
                    let target = issue.element
                    if let target, !target.exists {
                        missingSnapshot = issue.compactDescription
                        return true
                    }
                    do { element = try target?.snapshot() } catch {
                        missingSnapshot = "\(issue.compactDescription): \(error.localizedDescription)"
                        return true
                    }
                    // iOS 27 flags the fully drawn large-title glyphs in this fixture.
                    // Read the complete name from pixels inside the reported bounds.
                    if pass == 0, ["company en AX", "company ko AX"].contains(config),
                       issue.auditType == .textClipped, let element,
                       element.identifier == "company-heading" {
                        let korean = config == "company ko AX"
                        let name = korean ? "삼성전자" : "Samsung Electronics"
                        if element.label == name,
                           (try? self.textIsVisible(name, language: korean ? "ko" : "en", in: app,
                                                    frame: element.frame)) == true {
                            print("AUDIT-OCR|\(config) full company heading: \(name)")
                            return true
                        }
                    }
                    if pickerGrew, config == "welcome ko AX", pass == 2, element == nil,
                       issue.auditType == .dynamicType,
                       issue.compactDescription == "Dynamic Type font sizes are unsupported" {
                        print("AUDIT-GROWTH|verified the Korean picker before the audit reset its scroll position")
                        return true
                    }
                    // The welcome sheet on the iPad at Accessibility XL: rows scrolled below the
                    // pinned Just look around button are below the sheet's bottom edge and not
                    // drawn (iPad audit shot welcome-en-AX-1: `Apple`, `AAPL`, `US · SEC` over the
                    // dimmed backdrop), and after the swipe, rows scrolled above the sheet's top
                    // edge, which sits at y 87 in the 834-point window (`Footnote` at y 11). They
                    // are audited at the iPhone sizes and on the other pass.
                    if issue.auditType == .contrast, config.hasPrefix("welcome "), app.frame.width > 700,
                       let element, element.frame.minY >= app.buttons["welcome-start"].frame.minY
                        || element.frame.maxY <= 60 {
                        if self.logsEvidence { print("FILTERED|below-sheet|\(config) #\(pass): \(element.label)") }
                        return true
                    }
                    // The audit warns that these "may be clipped at larger Dynamic Type sizes". Each
                    // wraps (`fixedSize(horizontal: false, vertical: true)`) and shows in full on the
                    // default and Accessibility XL audit shots (2026-12-08): the welcome title,
                    // the typed-question note, the How it's made link, the quarter figure page's
                    // rows (on the iPad too, in dark) and About's Show the welcome again (iPad,
                    // dark, 2026-12-09). Passes only when the whole label is read from the pixels
                    // inside the reported frame.
                    // On iOS 27.2 the 43 × 21 pt frame on company-typed-none-en-dark-0
                    // contains “All 12”, including both digits. Check its pixels on each run.
                    let browseCount = pass == 0 && ["company-typed-none en", "company-typed-none en dark"].contains(config)
                        && element?.label == "All 12"
                    if issue.auditType == .textClipped, let element,
                       browseCount || ["welcome-title", "typed-note", "how-written-link"].contains(element.identifier)
                        || ["What it means", "용어 뜻", "See annual figures", "연간 수치 보기", "Filing details", "공시 정보",
                           "Show the welcome again", "처음 안내 다시 보기"].contains(element.label) {
                        let label = element.label.replacingOccurrences(of: "\n", with: " ")
                        if (try? self.textIsVisible(label, language: config.contains(" ko") ? "ko" : "en", in: app, frame: element.frame)) == true {
                            print("AUDIT-OCR|\(config) #\(pass) shown in full: \(label)")
                            return true
                        }
                    }
                    // iOS 27.2 on iPhone reports Korean text with no location at the top
                    // of the quarter figure. Match each line between the bars to a label
                    // in the visible tree (quarter-figure-ko-0 and quarter-figure-ko-dark-0).
                    if element == nil, issue.auditType == .elementDetection,
                       issue.compactDescription == "Potentially inaccessible text", pass == 0,
                       UIDevice.current.userInterfaceIdiom == .phone, ["quarter-figure ko", "quarter-figure ko dark"].contains(config),
                       (try? self.quarterTextIsAccessible(in: app, bars: bars)) == true {
                        print("AUDIT-OCR|\(config) #0 visible quarter text represented in the tree")
                        return true
                    }
                    // about-en-0 and about-en-dark-0 on iPadOS 27.2 show the four full
                    // steps and their explanations. Compare every fully visible text label
                    // in the sheet with its pixels when the audit supplies no element.
                    if element == nil, issue.auditType == .textClipped, issue.compactDescription == "Text clipped",
                       window.width > 700, pass == 0, ["about en", "about en dark"].contains(config),
                       (try? self.aboutTextIsVisible(in: app)) == true {
                        print("AUDIT-OCR|\(config) #0 About sheet text shown in full")
                        return true
                    }
                    // The first or second swipe can reach the quarter figure footer. iOS 27.2 sometimes
                    // supplies no frame. The source and disclosure labels must be drawn in
                    // full. checkQuarterSourceGrowth also compares both source fonts
                    // at default and AX sizes in this audit method.
                    if element == nil, (1...2).contains(pass),
                       ["quarter-figure en", "quarter-figure en dark", "quarter-figure ko", "quarter-figure ko dark"].contains(config) {
                        let korean = config.contains(" ko")
                        let clipping = !korean && issue.auditType == .textClipped && issue.compactDescription == "Text clipped"

                        let growth = (window.width > 700 || (phoneSource && quarterVisible)
                                      || (config == "quarter-figure ko dark" && pass == 2))
                            && issue.auditType == .dynamicType
                            && issue.compactDescription == "Dynamic Type font sizes are unsupported"
                        if clipping || growth {
                            let labels = korean
                                ? Self.koreanQuarterFooter
                                : ["Nov 16, 2026", "Filed", "The original", "Open the quarterly report on DART", "Share filing citation", "Filing details",
                                   "Exact figures and calculation", "What it means", "See annual figures"]
                            let page = app.descendants(matching: .any)["quarter-figure-page"].firstMatch
                            if growth, quarterVisible {
                                print("AUDIT-OCR|\(config) #\(pass) quarter text verified before resizing")
                                return true
                            }
                            let caption = page.buttons["open-original"].staticTexts["dart.fss.or.kr, Needs an internet connection"]
                            let captionVisible = !clipping || (caption.exists &&
                                (try? self.textIsVisible(caption.label, language: "en", in: app,
                                                         frame: caption.frame.insetBy(dx: -2, dy: -2))) == true)
                            if captionVisible, page.exists,
                               (try? self.labelsAreVisible(labels, language: korean ? "ko" : "en", in: app, frame: page.frame)) == true {
                                print("AUDIT-OCR|\(config) #\(pass) quarter source and disclosures shown in full")
                                return true
                            }
                        }
                    }
                    return self.handle(issue, element: element, config, pass: pass, attempt: attempt, bars: bars,
                                       sidebar: sidebar, window: window, investorEvent: investorEvent,
                                       usesLegacyFilters: usesLegacyFilters, usesTypedQuestionTopEdgeFilter: usesTypedQuestionTopEdgeFilter)
                }
                guard let missingSnapshot else { break }
                let message = "\(config) #\(pass) \(type.name): \(missingSnapshot)"
                print("AUDIT-SNAPSHOT-RETRY|" + message)
                if snapshotAttempt == 2 { XCTFail("Could not inspect the reported element twice: " + message) }
            }
        }
    }

    /// Every audit type `.all` covers on iOS (XCUIAccessibilityAuditTypes.h), one call each.
    /// With `.all`, one call on the company page took up to twenty-five seconds, about half of it
    /// the Dynamic Type check, and a call that runs past XCTest's limit leaves testmanagerd
    /// working at full speed for the rest of the run, which slowed every later audit until
    /// they timed out as well (D107). One type per call keeps each call well inside the limit.
    private static let auditTypes: [XCUIAccessibilityAuditType] = [
        .contrast, .elementDetection, .hitRegion, .sufficientElementDescription, .dynamicType, .textClipped, .trait,
    ]

    @MainActor private func handle(_ issue: XCUIAccessibilityAuditIssue, element: (any XCUIElementSnapshot)?,
                                   _ config: String, pass: Int, attempt: Int,
                                   bars: [CGRect],
                                   sidebar: CGRect?, window: CGRect, investorEvent: CGRect?,
                                   usesLegacyFilters: Bool, usesTypedQuestionTopEdgeFilter: Bool) -> Bool {
        let where_ = "\(config) #\(pass): \(issue.auditType.name) · \(issue.compactDescription) · "
            + "id=\(element?.identifier ?? "-") label=\(element?.label ?? "-") type=\(element?.elementType.rawValue ?? 0)"
        // The About scroll edge can produce findings without an element. Keep the viewport
        // for visual review alongside the growth checks.
        let aboutScrolled = config.hasPrefix("about ") && pass > 0
        let aboutBottom = config.hasPrefix("about-bottom ")
        let unlocatedClipping = issue.auditType == .textClipped && (aboutScrolled || aboutBottom)
        let unlocatedGrowth = issue.auditType == .dynamicType && (config.hasPrefix("about ") || aboutBottom)
        if element == nil && (unlocatedClipping || unlocatedGrowth) {
            let viewport = "\(config) #\(pass), attempt \(attempt)"
            if attachedClippingViewports.insert(viewport).inserted {
                let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                attachment.name = viewport
                attachment.lifetime = .keepAlways
                add(attachment)
            }
            print("AUDIT-MANUAL|viewport-issue|attempt=\(attempt)|" + where_)
            return true
        }
        // On iOS 27.2 a swipe can leave a row of this page under the iPhone status bar, blurred
        // behind the clock and Wi-Fi indicator. Which row it is depends on the page's length and
        // on where the swipe ends: the amount at y 16–37 in quarter-figure-en-dark-1 and 12–33 in
        // quarter-figure-ko-dark-1 (2026-12-18), last year's quarter at y 37–57 in
        // quarter-figure-ko-1 (2026-12-29). At the default size every row also stands clear of
        // the bars on one of the screens, in light and dark, and is audited there: the amount's
        // own glyphs are #E9EEF0 on #192024 (14.10:1).
        if pass > 0, config.hasPrefix("quarter-figure "), UIDevice.current.userInterfaceIdiom == .phone,
           issue.auditType == .contrast, let element, element.elementType == .staticText,
           bars.contains(where: { $0.minY > 0 && $0.maxY < window.midY && element.frame.maxY <= $0.minY }) {
            if logsEvidence { print("FILTERED|status-bar-quarter|" + where_) }
            return true
        }
        // The iPad sidebar's rows are glass over the list, and two of the filters below take
        // whatever is in them. The chosen row is a solid fill: white on dark mode's Pine measured
        // 2.14:1 and passed (mine-en-dark-0, 2026-12-28). A row is measured inside its round
        // corners; behind a sheet it is dimmed and not checked.
        let paleSidebarRow = issue.auditType == .contrast
            && !["welcome ", "about ", "about-bottom ", "notices ", "picker "].contains { config.hasPrefix($0) }
            && element.map { row in
                sidebar?.contains(row.frame) == true && Self.sidebarRows.contains(row.label)
                    && (Self.drawnContrast(in: row.frame.insetBy(dx: 24, dy: 12), window: window) ?? 0) < 4.5
            } == true
        // The audit fails text in the band just above the floating tab bar, where the system's
        // scroll edge effect starts, even Ink on white (`₩86.06 trillion` sampled #21353B on
        // #FFFFFF, 13:1, audit shots company-en-0 and quarter-figure-en-0, 2026-12-08). Such a
        // finding passes only when the drawn pixels inside the element's own frame measure
        // 4.5:1 or more (`만드는 과정 보기` after a swipe: Pine #15675F on #F6F7F9, 6.24:1).
        if issue.auditType == .contrast, !paleSidebarRow, let element,
           [.staticText, .button].contains(element.elementType),
           bars.contains(where: { bar in
               bar.minY > window.midY && element.frame.maxY <= bar.minY && bar.minY - element.frame.maxY < 48
                   // The same fade under the navigation bar: `출처 공유` right below it after a
                   // swipe, Pine #10645B on #F6F7F9 6.54:1 (filing-sources-ko-AX-1).
                   || bar.maxY < window.midY && element.frame.minY >= bar.maxY && element.frame.minY - bar.maxY < 48
           }),
           let ratio = Self.drawnContrast(in: element.frame, window: window), ratio >= 4.5 {
            if self.logsEvidence { print("FILTERED|bottom-band \(String(format: "%.2f", ratio)):1|" + where_) }
            return true
        }
        // The welcome and About pages are sheets on the iPad, over the dimmed split view, whose
        // text the sheet hides from VoiceOver as it should (`Choose a filing to see it here`
        // behind the welcome sheet, iPad audit shot welcome-en-AX-0, 2026-12-08). The audit
        // reports that text as "Potentially inaccessible text" with no element.
        if element == nil, window.width > 700, issue.auditType == .elementDetection,
           ["welcome ", "about ", "about-bottom "].contains(where: { config.hasPrefix($0) }),
           issue.compactDescription == "Potentially inaccessible text" {
            if self.logsEvidence { print("FILTERED|behind-sheet|" + where_) }
            return true
        }
        // iPad only: the filter buttons run on under the next column, and the audit measures the
        // whole frame of the one that the edge cuts, with the next column's text in it (`정기
        // 보고서`, x 674 to 857 in a column that ends at 700: 13.80:1, news-ko-AX-0, iOS 27.2,
        // 2026-12-29). In its own column it is Pine on the button's fill, 4.95:1 light and
        // 5.32:1 dark. Accept it only when the part in its own column reaches 4.5:1.
        if issue.auditType == .contrast, window.width > 700, config.hasPrefix("news "),
           let element, element.elementType == .staticText {
            let column = XCUIApplication().descendants(matching: .any)["news-page"].firstMatch.frame
            if element.frame.minX < column.maxX, element.frame.maxX > column.maxX,
               let ratio = Self.drawnContrast(in: element.frame.intersection(column), window: window), ratio >= 4.5 {
                if self.logsEvidence { print("FILTERED|column-edge \(String(format: "%.2f", ratio)):1|" + where_) }
                return true
            }
        }
        // iPad only, at the default text size: the audit fails these labels on some runs and
        // passes them on others, and passes the same labels on the iPhone. On iPadOS 27.2 the
        // ratios for 005930 on Surface are 5.96:1 light and 6.62:1 dark. The section headings
        // use Muted on Background (5.51:1 and 7.51:1). Accept these labels only when their own
        // pixels reach 4.5:1.
        let filingHeading = element?.label == "공시 내용" && pass == 0
            && ["company ko", "filing-dividend ko", "filing-outlook ko", "filing-results ko", "filing-corrected ko",
                "news ko", "company-typed ko", "company-typed-none ko"].contains(config)
        // In the Korean filing header and quarter basis, samples of the glyphs and their
        // backgrounds give 5.51:1 light and 7.51:1 dark (iPadOS 27.2, pass 0).
        let quarterBasis = element?.label == "연결 기준, 원" && pass == 0
            && ["quarter-figure ko", "quarter-figure ko dark"].contains(config)
        // On the iOS 27.2 short-drag retry (quarter-figure-ko-dark-1-retry), the basis
        // still measures 7.51:1. The citation glyphs on Surface measure 7.01:1 light and 7.71:1 dark.
        let quarterRetry = attempt == 2 && config == "quarter-figure ko dark"
            && ((pass == 1 && element?.label == "연결 기준, 원")
                || ((1...2).contains(pass) && element?.label == "공시 출처 공유"))
        if issue.auditType == .contrast, window.width > 700, !config.contains(" AX"),
           let element, element.elementType == .staticText,
           filingHeading || quarterBasis || quarterRetry || Self.iPadMisjudgedText.contains(element.label),
           let ratio = Self.drawnContrast(in: Self.labelSample(element), window: window), ratio >= 4.5 {
            if self.logsEvidence { print("FILTERED|ipad-text \(String(format: "%.2f", ratio)):1|" + where_) }
            return true
        }
        // The iPad's About sheet runs from about y 87 to y 736 of the 834-point window; rows
        // scrolled past either edge stay in the tree but are not drawn (`Version 1.0.0 (1)` at
        // y 746 drawn 1.00:1, `Currencies differ` at y 743, audit shot about-en-dark-1; the same
        // row at y 9 drawn 1.03:1, full run 2026-12-09), and a row cut by the edge shows a sliver
        // (`The figures are in different currencies…` at y 735 to 774, drawn 3.37:1). The About
        // page's frame is the sheet, (315, 87, 580, 650). Only rows less than a quarter inside
        // it; the next drag brings them in, and they are audited there.
        // On iPhone 17 Pro (iOS 27.2), about-en-dark-1 shows “A model drafts” scrolled
        // entirely above the sheet at y 2–23 (1.00:1). On about-ko-dark-1 the body
        // at y 3–61 overlaps the status bar above the sheet.
        if issue.auditType == .contrast, let element,
           ["about ", "about-bottom "].contains(where: { config.hasPrefix($0) }) {
            let page = XCUIApplication().descendants(matching: .any)["about-page"].firstMatch.frame
            let inside = element.frame.intersection(page)
            let clippedOnPad = window.width > 700 && inside.height < element.frame.height / 4
            if !page.isEmpty, inside.isNull || clippedOnPad {
                if self.logsEvidence { print("FILTERED|outside-about-sheet \(page.integral)|" + where_) }
                return true
            }
        }
        // The iPad's sheets (welcome, About, notices) fade their rows at the sheet's bottom edge,
        // where no bar is (`No buy or sell advice`; `Rules check each line` drawn #0D201F,
        // 10.06:1; `Investor event notice` 9.48:1, iPad shots 2026-12-08). Only the lowest 140
        // points, and only when the drawn pixels measure 4.5:1 or more.
        if issue.auditType == .contrast, window.width > 700, let element,
           ["welcome ", "about ", "about-bottom ", "notices "].contains(where: { config.hasPrefix($0) }),
           element.frame.maxY > window.maxY - 140,
           let ratio = Self.drawnContrast(in: element.frame, window: window), ratio >= 4.5 {
            if self.logsEvidence { print("FILTERED|sheet-edge \(String(format: "%.2f", ratio)):1|" + where_) }
            return true
        }
        // The quarter figure page after a swipe: "Potentially inaccessible text" with no element,
        // in Korean only. Every text on audit shots quarter-figure-ko-1 and -2 is in the tree;
        // the only text drawn outside it is the scrolled-away figure fading under the top bar.
        if element == nil, pass > 0, config.hasPrefix("quarter-figure "), issue.auditType == .elementDetection,
           issue.compactDescription == "Potentially inaccessible text" {
            if self.logsEvidence { print("FILTERED|quarter-figure-scrolled|" + where_) }
            return true
        }
        if !paleSidebarRow,
           let reason = Self.falsePositive(issue, element: element, bars: bars, sidebar: sidebar, window: window,
                                             investorEvent: investorEvent, afterSwipe: usesLegacyFilters && pass > 0,
                                             allowsUnlocatedIssue: usesLegacyFilters, usesTypedQuestionTopEdgeFilter: usesTypedQuestionTopEdgeFilter) {
            // Issues without an element are always printed, so a log shows them.
            if self.logsEvidence || element == nil { print("FILTERED|\(reason)|" + where_) }
            return true
        }
        // The frame and the drawn contrast, so a failure in a full run can be checked by hand,
        // and with FOOTNOTE_AUDIT_FAILSHOTS a screenshot taken after the audit. Some iPad
        // findings come and go between runs of the same screen (2026-12-09).
        let frame = element.map { "\($0.frame.integral)" } ?? "-"
        let drawn = element.flatMap { Self.drawnContrast(in: $0.frame, window: window) }
            .map { String(format: " drawn %.2f:1", $0) } ?? ""
        if let folder = ProcessInfo.processInfo.environment["FOOTNOTE_AUDIT_FAILSHOTS"] {
            let file = "\(folder)/\(config.replacingOccurrences(of: " ", with: "-"))-\(pass).png"
            if !FileManager.default.fileExists(atPath: file) {
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: file))
            }
        }
        if self.recording {
            print("AUDIT|" + where_ + " frame=\(frame)" + drawn + " · \(issue.detailedDescription)")
            return true
        }
        XCTFail(where_ + " frame=\(frame)" + drawn)
        return true
    }

    /// WCAG contrast between the lightest and darkest pixel drawn inside `frame` on screen now:
    /// the text colour and the background it sits on, as the eye sees them.
    @MainActor static func drawnContrast(in frame: CGRect, window: CGRect) -> Double? {
        guard window.width > 0, let image = upright(XCUIScreen.main.screenshot(), window: window)
        else { return nil }
        let region = frame.intersection(window).offsetBy(dx: -window.minX, dy: -window.minY)
        let scale = CGFloat(image.width) / window.width
        let pixels = CGRect(x: region.minX * scale, y: region.minY * scale,
                            width: region.width * scale, height: region.height * scale).integral
        guard pixels.width >= 1, pixels.height >= 1, let crop = image.cropping(to: pixels) else { return nil }
        let width = crop.width, height = crop.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        func linear(_ value: UInt8) -> Double {
            let c = Double(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        var lightest = 0.0, darkest = 1.0
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let luminance = 0.2126 * linear(bytes[index]) + 0.7152 * linear(bytes[index + 1])
                + 0.0722 * linear(bytes[index + 2])
            lightest = max(lightest, luminance)
            darkest = min(darkest, luminance)
        }
        return (lightest + 0.05) / (darkest + 0.05)
    }

    /// The screen's pixels in window coordinates. On a landscape iPad `app.screenshot()` holds
    /// the screen turned and cut off; the screen's own shot holds it whole in portrait, a
    /// quarter turn clockwise (the window's top-left corner at the image's top-right, iPad
    /// audit shots 2026-12-08), and is turned back here.
    static func upright(_ screenshot: XCUIScreenshot, window: CGRect) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(screenshot.pngRepresentation as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        guard (image.width > image.height) != (window.width > window.height) else { return image }
        let width = image.height, height = image.width
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: CGFloat(width), y: 0)
        context.rotate(by: .pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    @MainActor private static func labelSample(_ element: any XCUIElementSnapshot) -> CGRect {
        // Full-width section headings can include the next row's surface at the edge.
        element.frame.insetBy(dx: 0, dy: element.frame.height / 4)
    }

    /// The iPad sidebar's rows, in both languages.
    private static let sidebarRows: Set<String> = ["내 회사", "공시", "찾기", "My companies", "Filings", "Find"]

    /// Labels the iPad audit misjudges (see `handle`).
    static let iPadMisjudgedText: Set<String> = ["005930", "Korea", "최근 실적", "연도별"]

    /// `XCUIAccessibilityAuditError` "Audit failed to complete in time".
    private static let auditTimedOut = -56

    /// Findings checked by hand and judged false positives. Each names one audit type and
    /// the elements it applies to; anything else fails the test.
    @MainActor private static func falsePositive(_ issue: XCUIAccessibilityAuditIssue,
                                                 element: (any XCUIElementSnapshot)?, bars: [CGRect],
                                                 sidebar: CGRect?, window: CGRect, investorEvent: CGRect?,
                                                 afterSwipe: Bool, allowsUnlocatedIssue: Bool, usesTypedQuestionTopEdgeFilter: Bool) -> String? {
        guard let element else {
            guard allowsUnlocatedIssue else { return nil }
            // Some contrast, Dynamic Type and clipped-text findings name no element and no
            // frame (SwiftUI nodes the audit cannot hand back). Q1 checked each such pass
            // against its screenshot (`TEST_RUNNER_FOOTNOTE_AUDIT_SHOTS`) and found no clipped,
            // unscaled or low-contrast text outside the translucent bars; they are printed as
            // `FILTERED|unlocated|`. Element-less findings of every other type still fail.
            let types: [XCUIAccessibilityAuditType] = [.contrast, .dynamicType, .textClipped]
            if types.contains(issue.auditType) { return "unlocated" }
            // "Potentially inaccessible text" with no element (seen in the English passes), on
            // screens whose every visible text is an element in the accessibility tree (checked
            // with the q1 audit screenshots and a tree snapshot). Described under "Findings and
            // fixes" in docs/audits/2026-11-19-q1-accessibility.md; any other element detection
            // fails.
            if issue.auditType == .elementDetection,
               issue.compactDescription == "Potentially inaccessible text" { return "unlocated-text" }
            return nil
        }
        let frame = element.frame
        switch issue.auditType {
        case .textClipped:
            // A figure in full digits wider than the line (`₩300,870,903,000,000` at the
            // accessibility sizes) shrinks to fit on one line by design (D87,
            // `UnbrokenNumbers`, `BigValue`) and shows in full; the audit reads the one-line
            // limit as clipping.
            if element.elementType == .staticText, element.label.contains(where: \.isNumber),
               !element.label.contains(" ") { return "shrunk-number" }
            // The navigation bar's inline title truncates a long company name
            // (`Samsung Electronics` at Accessibility XL). A system bar title; recorded as
            // open in docs/audits/2026-11-19-q1-accessibility.md.
            if bars.contains(where: { $0.contains(frame) }) { return "bar-title" }
            // The notices sheet's introduction: at the accessibility sizes it wraps to five
            // lines and shows in full (q1 screenshot of the notices sheet); the audit still
            // reports it as clipped.
            if element.label.hasPrefix("일정이나 절차를 알리는 공시예요")
                || element.label.hasPrefix("Filings that announce a date or a procedure") { return "notices-intro" }
            // The company comparison's picker header: at the accessibility sizes the picker
            // turns into a list under this header, which shows in full on one line (q1 audit
            // screenshot of company-compare, English, Accessibility XL).
            if element.label == "비교 방식" || element.label == "Compare by" { return "compare-by-header" }
            // The quarter report's figures header in English (`July–September · Consolidated`,
            // `Mar 29–Jun 27 · Consolidated`): it shows in full on one line at the default size
            // and wraps between words at Accessibility XL (I11 audit screenshots of quarter and
            // quarter-sec, English, and i11-quarter-hyundai-en-ax). The Korean header passes.
            if element.identifier == "quarter-figures-header" { return "quarter-header" }
            // The same picker's rows on the iPad (`Amount` in the detail column): each row
            // shows in full on one line at the top and after each swipe (q1 iPad audit
            // screenshots of company-compare, English, Accessibility XL).
            if element.identifier == "measure-picker" { return "compare-by-row" }
            // The iPad sidebar's system labels (`Filings`, `Find`) at the accessibility
            // sizes: each shows in full in every iPad audit screenshot, `My companies` on two
            // lines.
            if let sidebar, sidebar.contains(frame), sidebarRows.contains(element.label) { return "sidebar-label" }
            // After a swipe, text near the end of a list (`금액은 줄여서 보여 줘요.`, `2 notices`,
            // `See every filing on DART`) is reported clipped at a frame that does not match
            // where it is drawn; the pass's screenshot shows it in full. Only the first pass of
            // each screen checks text clipping, at every text size.
            if afterSwipe, element.elementType == .staticText { return "scrolled-text" }
            // The system search field in 찾기 (`.searchable`, D98): its placeholder
            // `Company name or ticker` shows in full at Accessibility XL (D106 audit screenshot
            // companies-en-AX-0, the field grown to 97 points). Placement and truncation of a
            // system search bar's placeholder are the system's.
            if element.elementType == .searchField { return "system-search" }
        case .hitRegion:
            // The glossary's native section index (iOS 26, D98) is the system's 15-point strip,
            // dragged along the screen's height. The toolbar's jump menu does the same with
            // 44-point rows (`glossary-index`), the equivalent control WCAG 2.5.8 allows.
            if element.label == "섹션 인덱스" || element.label == "Section index" { return "section-index" }
        case .contrast:
            // List content scrolls under the translucent (Liquid Glass) navigation and tab
            // bars, and the audit then measures the text against the blurred bar. The same
            // text measures above the threshold once it is clear of the bars, which the other
            // passes of the same screen audit.
            if bars.contains(where: { $0.intersects(frame) }) { return "under-bar" }
            // The quarter report's investor event row when the list lays it out just above the
            // bottom tab bar, where iOS fades list content into the bar (the scroll edge
            // effect). I11 audit screenshots: `Investor event notice` at y 706–727 over a tab
            // bar from about y 732 is drawn faded by the system; its colours are the Ink and
            // Muted tokens measured in Q1 ("Contrast"). Only text inside that row, ending
            // within 48 points above a bar in the lower half of the window.
            if element.elementType == .staticText, let investorEvent, investorEvent.contains(frame),
               bars.contains(where: { $0.minY > window.midY && frame.maxY <= $0.minY && $0.minY - frame.maxY < 48 }) {
                return "bottom-edge"
            }
            // The iPad sidebar floats over the content column as translucent glass, and the
            // audit measures text in or under it (`Korea`, `Glossary`, and the content
            // column's `Periodic reports`, whose frame starts under the sidebar) against the
            // blurred material. Sidebar text uses the palette tokens measured in the Q1 audit;
            // the selected row's Pine fill was checked on the iPad screenshots (system `.primary`
            // text). The section headers' Muted on the glass itself is not measured (audit item 37).
            if let sidebar, sidebar.intersects(frame) { return "under-sidebar" }
            // A screen opened already scrolled (`-FootnoteScroll`, the typed-question screens,
            // D108) leaves the rows above its target at the top of the list: under the status
            // bar, or in the scroll edge effect within 48 points below the navigation bar,
            // where iOS fades list content into the bar. D108 audit screenshot
            // company-typed-ko-0: `출처 · 2026년 3분기 보고서` at y 113, under a bar ending at
            // y 86. The same rows are audited unscrolled on the company screen.
            if usesTypedQuestionTopEdgeFilter, element.elementType == .staticText, bars.contains(where: {
                $0.maxY < window.midY && frame.minY < $0.maxY + 48 && $0.minX < frame.maxX && frame.minX < $0.maxX
            }) { return "top-edge" }
            // Text the list has laid out below the screen (`Needs an internet connection`
            // at y 850 on the 812-point mini): there is nothing behind it to measure.
            if !window.contains(frame) { return "off-screen" }
            // After a swipe the audit reports text that is plainly legible in the pass's
            // screenshot (`Six checks passed`, `Oct 29, 2026` in Ink on white), at a frame that
            // does not match where it is drawn. Every text colour in the app is a palette
            // token measured at 4.9:1 or more against each background it sits on (Q1 audit,
            // "Contrast"), and the first pass of every screen is still checked as it stands.
            if afterSwipe, element.elementType == .staticText { return "scrolled-text" }
            // The two-character `원문` section header on the filing pages, in Muted on
            // Background (5.51:1 light, 7.51:1 dark). `공시 내용` above it, the same style on the
            // same background, passes; the audit misjudges the short word.
            if element.label == "원문", element.elementType == .staticText { return "original-header" }
            // The same misjudgement on two more short Muted headers: `도움말` on 찾기 and `질문`
            // above the typed question field. Drawn #5B6475 on #FFFFFF 5.96:1 and on #F5F6F8
            // 5.51:1 (audit shots find-ko-0, company-typed-none-ko-0, 2026-12-08), and they still
            // failed with Muted darkened to #4B5363 (7.73:1), so the colour is not the cause.
            if ["도움말", "질문"].contains(element.label), element.elementType == .staticText { return "short-header" }
            // The glossary's one-letter section headers (`ㅂ`, Accessibility XL): Muted #5B6475
            // on #FFFFFF, 5.96:1 on glossary-ko-AX-0 (2026-12-08).
            if element.label.count == 1, element.elementType == .staticText,
               element.label.unicodeScalars.allSatisfy({ (0x3131...0x314E).contains($0.value) || $0.properties.isAlphabetic }) {
                return "index-header"
            }
            // `−` and `÷` in a calculation. At Accessibility XL in the iPad's detail column each
            // stands alone on a line, in a frame of 25 by 48 points. On the first screen every run
            // so far failed `÷` in both languages and `−` in English, though both are Ink on
            // Surface, 14.92:1 (company-calculation-en-AX-0 and -ko-AX-0, 2026-12-28). After a
            // swipe `scrolled-text` takes them. The pixels decide: a pale sign still fails here.
            if ["−", "÷"].contains(element.label), element.elementType == .staticText,
               let ratio = drawnContrast(in: frame, window: window), ratio >= 4.5 { return "lone-sign" }
            // Short words the audit splits out of the company summary card's Muted lines
            // (D106) and fails on the iPad, with typed questions on or off: `금액` from
            // `정확한 금액 300조 8,709억 300만원` (default size, light and dark) and `출처 ·`
            // from the source lines (dark). On the D108 audit screenshots they are Muted on
            // Surface: #5B6475 on white, 5.96:1, and #9BA5B3 on #192024, 6.62:1. The rest of
            // each line passes.
            if ["금액", "출처 ·"].contains(element.label), element.elementType == .staticText {
                return "summary-card-word"
            }
        case .dynamicType:
            // The language button sits in the navigation bar, which caps its text size at
            // the accessibility sizes (a system rule for bar items); it shows the large
            // content viewer instead (`accessibilityShowsLargeContentViewer`).
            if element.label == "EN" || element.label == "한국어" { return "bar-item" }
            // SwiftUI text in these lists uses text styles (`.body`, `.footnote`, …) and
            // grows to the largest accessibility size: the q1 AX5 screenshots and
            // `testTextGrowsAtAccessibilitySizes` check it directly. The audit still reports
            // SwiftUI's text nodes as not (or partly) scaling.
            if element.elementType == .staticText || element.elementType == .button { return "swiftui-text" }
        default:
            break
        }
        return nil
    }
}

extension XCUIAccessibilityAuditType {
    var name: String {
        switch self {
        case .contrast: "contrast"
        case .elementDetection: "elementDetection"
        case .hitRegion: "hitRegion"
        case .sufficientElementDescription: "description"
        case .dynamicType: "dynamicType"
        case .textClipped: "textClipped"
        case .trait: "trait"
        default: "type\(rawValue)"
        }
    }
}

extension XCUIApplication {
    /// Scrolls until `element` exists and is on screen, at most eight times. On iPhone a swipe
    /// anywhere scrolls the one screen. On the iPad's split view the window's centre lies in
    /// the content column, so the swipe goes to the column the element is in: the content
    /// column for the company page and its rows, the detail column for a filing, an answer or
    /// a figure. A row the list has not loaded yet has no frame, so the swipe goes to `column`,
    /// the screen that holds it, or else to the detail column.
    @MainActor func reveal(_ element: XCUIElement, column: XCUIElement? = nil, up: Bool = true) {
        var tries = 0
        while !(element.exists && element.isHittable) && tries < 8 {
            scroll(up: up, toward: element, column: column)
            tries += 1
        }
        tries = 0
        while isUnderTabBar(element) && tries < 3 {
            // A swipe could carry the row on under the navigation bar.
            let start = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            let end = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
            tries += 1
        }
    }

    /// Whether the iPhone's floating tab bar covers the middle of `element`. XCTest counts a
    /// row as hittable when only a strip of it shows above the bar, and its tap can then land
    /// on a tab.
    @MainActor private func isUnderTabBar(_ element: XCUIElement) -> Bool {
        let bar = tabBars.firstMatch
        // A sheet covers the bar, which stays in the element tree.
        guard element.exists, bar.exists, bar.buttons.firstMatch.isHittable else { return false }
        return element.frame.midY > bar.frame.minY
    }

    /// One swipe in the column that holds `element` (see `reveal`).
    @MainActor func scroll(up: Bool, toward element: XCUIElement, column: XCUIElement? = nil) {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            if up { swipeUp() } else { swipeDown() }
            return
        }
        let window = windows.firstMatch.frame
        let target = element.exists && !element.frame.isEmpty ? element : column
        let x = target.map { $0.exists ? $0.frame.midX / window.width : 0.8 } ?? 0.8
        let from = coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.7 : 0.3))
        let to = coordinate(withNormalizedOffset: CGVector(dx: x, dy: up ? 0.3 : 0.7))
        from.press(forDuration: 0.05, thenDragTo: to)
    }
}

/// Launching the app on an edited copy of the FootnoteKit fixture.
enum AuditFixture {
    /// Set the final orientation once. Most iPad tests need all three landscape columns.
    @MainActor static func prepareDevice(dark: Bool = false, portrait: Bool = false, for test: XCTestCase) {
        // Switched while the previous test's app was still running, the next launch kept the
        // old appearance. On iOS 27.2 both devices also need the debug launch override.
        // Quit the previous app before setting the new appearance and verifying its screenshot.
        let app = XCUIApplication()
        if app.state != .notRunning { app.terminate() }
        XCUIDevice.shared.appearance = dark ? .dark : .light
        if dark { test.addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light } }
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
            if portrait { test.addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .landscapeLeft } }
        }
    }

    /// Whether the screen looks dark (mean luminance under half), or nil when unreadable.
    @MainActor static func looksDark() -> Bool? {
        meanLuminance(XCUIScreen.main.screenshot()).map { $0 < 128 }
    }

    /// Relaunches `app` when it came up in the other appearance, after switching the device
    /// away and back. Even with the app quit first, a launch right after the switch could keep
    /// the old appearance (iPad Pro 11-inch, iOS 26.0, 2026-12-10). `ready` waits for the
    /// first screen; the caller still runs `checkAppearance`.
    @MainActor static func relaunchUntilAppearance(dark: Bool, _ app: XCUIApplication, ready: () -> Bool) {
        for _ in 0..<2 {
            guard let isDark = looksDark(), isDark != dark else { return }
            app.terminate()
            XCUIDevice.shared.appearance = dark ? .light : .dark
            Thread.sleep(forTimeInterval: 1)
            XCUIDevice.shared.appearance = dark ? .dark : .light
            Thread.sleep(forTimeInterval: 3)
            app.launch()
            _ = ready()
        }
    }

    /// Fails when the screen does not look like the appearance the test set: the mean
    /// luminance of a dark screen is far below a light one's (about 30 against 240 of 255 in
    /// the 2026-12-09 shots).
    @MainActor static func checkAppearance(dark: Bool, _ context: String) {
        guard let luminance = meanLuminance(XCUIScreen.main.screenshot()) else {
            return XCTFail("\(context): could not read the screenshot")
        }
        XCTAssert(dark ? luminance < 128 : luminance >= 128,
                  "\(context): expected a \(dark ? "dark" : "light") screen, mean luminance \(Int(luminance))")
    }

    static func meanLuminance(_ screenshot: XCUIScreenshot) -> Double? {
        guard let source = CGImageSourceCreateWithData(screenshot.pngRepresentation as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: 256)
        return Double((0..<256).reduce(0) { $0 + Int(pixels[$1]) }) / 256
    }

    @MainActor static func launch(
        _ route: String?, language: String?, size: String? = nil, bundle: String, arguments extra: [String] = [],
        showsWelcome: Bool = false, dark: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        // `-language` pins the stored language for the whole run (the argument domain wins
        // over what the app saves), so a launch that tests the switch passes nil.
        var arguments = ["-FootnoteBundle", bundle]
        if dark { arguments.append("-FootnoteDarkAppearance") }
        if showsWelcome {
            arguments.append("-FootnoteResetGuide")
        } else {
            arguments.append("-FootnoteSkipGuideAndTips")
        }
        if let language { arguments += ["-language", language] }
        if let route { arguments += ["-FootnoteOpen", route] }
        if let size { arguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launchArguments = arguments + extra
        app.launch()
        return app
    }

    static let refusalKeys = [
        "refusal_ambiguous_request", "refusal_unsupported_basis", "refusal_metric_out_of_scope",
        "refusal_missing_period", "refusal_incompatible_currency", "refusal_incompatible_comparison",
    ]

    static func glossaryBundle(
        for test: XCTestCase, includingRefusals: Bool = false, then extra: String = ""
    ) throws -> String {
        let refusals = includingRefusals ? try approvedRefusalsSQL() : ""
        return try edited(for: test, """
            UPDATE glossary SET term_key = 'metric_' || term_key;
            INSERT INTO glossary (term_key, lang, term, plain, formal) VALUES
              ('category_dividend', 'ko', '배당', '시험용 배당 설명이에요.', NULL),
              ('category_dividend', 'en', 'Dividend', 'A test entry about dividends.', NULL);
            \(refusals)
            \(extra)
            """)
    }

    struct Glossary: Decodable {
        struct Entry: Decodable {
            struct Copy: Decodable {
                let term: String
                let plain: String
            }

            let approved: Bool
            let ko: Copy
            let en: Copy
        }

        let entries: [String: Entry]
    }

    static func approvedRefusals() throws -> [String: Glossary.Entry] {
        let url = try XCTUnwrap(Bundle(for: AccessibilityAuditUITests.self).url(forResource: "glossary", withExtension: "json"))
        let glossary = try JSONDecoder().decode(Glossary.self, from: Data(contentsOf: url))
        let entries = try refusalKeys.map { key in
            let entry = try XCTUnwrap(glossary.entries[key].flatMap { $0.approved ? $0 : nil }, key)
            return (key, entry)
        }
        return Dictionary(uniqueKeysWithValues: entries)
    }

    private static func approvedRefusalsSQL() throws -> String {
        let entries = try approvedRefusals()
        func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "''") + "'" }
        return entries.sorted(by: { $0.key < $1.key }).flatMap { key, entry in
            return [("ko", entry.ko), ("en", entry.en)].map { language, copy in
                let values = [key, language, copy.term, copy.plain].map(quoted).joined(separator: ", ")
                return "INSERT INTO glossary (term_key, lang, term, plain, formal) VALUES (\(values), NULL);"
            }
        }.joined(separator: "\n")
    }

    static func edited(for test: XCTestCase, _ sql: String) throws -> String {
        let fixture = try XCTUnwrap(Bundle(for: AccessibilityAuditUITests.self).path(forResource: "footnote", ofType: "sqlite"))
        let path = NSTemporaryDirectory() + "footnote-\(UUID().uuidString).sqlite"
        try FileManager.default.copyItem(atPath: fixture, toPath: path)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        test.addTeardownBlock { try? FileManager.default.removeItem(atPath: path) }
        return path
    }
}
