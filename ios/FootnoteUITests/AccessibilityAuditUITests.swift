import SQLite3
import Vision
import XCTest

/// Roadmap Q1: Apple's accessibility audit (contrast, element descriptions, hit regions,
/// clipped text, Dynamic Type, traits) on every screen, in Korean and English, at the
/// default text size, at an accessibility size and in dark mode. Each screen opens from a
/// debug launch route on a copy of the FootnoteKit fixture with glossary rows under the D81
/// keys, so the 용어 tab and every glossary link are present. The guide opens at first launch.
/// Long screens are audited at the top and after each swipe up.
///
/// Set `TEST_RUNNER_FOOTNOTE_AUDIT_RECORD=1` to print every issue (`AUDIT|…`) instead of
/// failing, when looking for new findings, and `TEST_RUNNER_FOOTNOTE_AUDIT_SHOTS=<folder>`
/// to save a screenshot of each audited pass there.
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
        var arguments: [String] = []
        var guidePage: Int?
        var readyButton: String?
        var readyRow: String?

        @MainActor func launch(language: String, size: String? = nil, bundle: String) -> XCUIApplication {
            AuditFixture.launch(route, language: language, size: size, bundle: bundle,
                                arguments: arguments, guidePage: guidePage)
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
        Screen(name: "figure", route: "figure=\(samsung)|revenue|2025"),
        Screen(name: "year-compare", route: "yearcompare=\(samsung)|revenue|2025"),
        Screen(name: "year-calculation", route: "yearcalc=\(samsung)|revenue|2025", swipes: 3),
        Screen(name: "picker", route: "picker=\(samsung)|revenue|2025"),
        Screen(name: "company-compare", route: "compare=\(samsung)|\(apple)|revenue|operating_margin|2025"),
        Screen(name: "company-calculation", route: "companycalc=\(samsung)|\(apple)|revenue|operating_margin|2025",
               swipes: 4),
        Screen(name: "refusal-missing-period", route: "compare=\(samsung)|\(apple)|revenue|growth_rate|2025"),
        Screen(name: "refusal-ambiguous", route: "compare=\(samsung)|\(apple)|revenue|none|2025"),
        Screen(name: "refusal-currency", route: "compare=\(samsung)|\(apple)|revenue|absolute_amount|2025"),
        Screen(name: "refusal-year", route: "yearcompare=\(apple)|revenue|2025"),
        Screen(name: "news", route: "news"),
        Screen(name: "glossary", route: "glossary"),
        Screen(name: "glossary-entry", route: "glossary=metric_revenue"),
        Screen(name: "guide-page-1", route: nil, swipes: 1, guidePage: 1, readyButton: "guide-next"),
        Screen(name: "guide-page-2", route: nil, swipes: 1, guidePage: 2, readyButton: "guide-start"),
        Screen(name: "about", route: "about", swipes: 16, readyButton: "about-close"),
        Screen(name: "about-bottom", route: "about", swipes: 0,
               arguments: ["-FootnoteScroll", "bottom"], readyButton: "guide-reopen",
               readyRow: "about-refusal_incompatible_comparison"),
        Screen(name: "answer-trend", route: "ask=\(samsung)|recent_trend", swipes: 3),
        Screen(name: "answer-buy", route: "ask=\(samsung)|should_buy", swipes: 0),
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
            if !app.buttons["guide-next"].waitForExistence(timeout: 5) {
                recordFailure("The Guide did not open from About in \(language)")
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
        let guideFirst = try XCTUnwrap(Self.screens.first { $0.name == "guide-page-1" })
        let guideLast = try XCTUnwrap(Self.screens.first { $0.name == "guide-page-2" })
        let about = try XCTUnwrap(Self.screens.first { $0.name == "about" })
        let aboutBottom = try XCTUnwrap(Self.screens.first { $0.name == "about-bottom" })
        typealias Probe = (screen: Screen, find: (XCUIApplication) -> XCUIElement)
        func textStartingWith(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        }
        let textProbes: [Probe] = [
            (figure, { $0.staticTexts["연도별"] }),
            (figure, { $0.staticTexts["회사가 사업으로 벌어들인 돈이에요."] }),
            (figure, { $0.buttons["compare-last-year"] }),
            (company, { $0.descendants(matching: .any)[Self.dividend].firstMatch }),
            (company, { $0.staticTexts["정기 보고서"] }),
            (guideFirst, { $0.staticTexts["공시를 쉬운 말로"] }),
            (guideFirst, { textStartingWith("기업을", in: $0) }),
            (guideLast, { $0.staticTexts["숫자는 공시에서 그대로"] }),
            (guideLast, { textStartingWith("모든", in: $0) }),
            (about, { $0.staticTexts["Footnote"] }),
            (about, { textStartingWith("한국과", in: $0) }),
        ]
        let controlProbes: [Probe] = [
            (guideFirst, { $0.buttons["guide-next"] }),
            (guideLast, { $0.buttons["guide-start"] }),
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
            while !(element.exists && element.isHittable) && tries < 10 {
                app.swipeUp(velocity: .slow)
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
            (guideFirst, { $0.staticTexts["guide-scope"] }),
            (aboutBottom, { $0.descendants(matching: .any)["about-refusal_incompatible_comparison"].firstMatch }),
        ]
        for language in ["ko", "en"] {
            verifyGrowth(longerCopy, language: language, minimumGrowth: 1.4)
        }
        verifyGrowth([
            (guideFirst, { textStartingWith("Company filings in", in: $0) }),
            (guideFirst, { textStartingWith("Pick a company", in: $0) }),
            (guideLast, { textStartingWith("Every number", in: $0) }),
            (guideLast, { textStartingWith("Figures come", in: $0) }),
            (about, { $0.staticTexts["Footnote"] }),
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
            // Under load an audit can run past XCTest's time limit ("Audit failed to complete
            // in time"). Once one has, every further audit of that launch timed out too (lane A
            // runs, 2026-11-26), so the screen is audited again from a fresh launch; a second
            // timeout fails that screen and the other screens are still audited.
            for attempt in 1...2 {
                do {
                    try auditScreen(screen, config, language: language, size: size, bundle: bundle, attempt: attempt)
                    break
                } catch let error as NSError where error.code == Self.auditTimedOut {
                    print("AUDIT-TIMEOUT|\(config): attempt \(attempt)")
                    if attempt == 2 { XCTFail("\(config): audit timed out twice") }
                }
            }
        }
    }

    @MainActor private func auditScreen(_ screen: Screen, _ config: String, language: String, size: String?,
                                        bundle: String, attempt: Int) throws {
        let app = screen.launch(language: language, size: size, bundle: bundle)
        defer { app.terminate() }
        guard screen.waitUntilReady(in: app) else {
            XCTFail("\(config): expected screen content did not appear")
            return
        }
        let isAboutTop = screen.name == "about"
        let isAboutBottom = screen.name == "about-bottom"
        let refusals = isAboutTop || isAboutBottom ? try AuditFixture.approvedRefusals() : [:]
        let lastRefusal = "refusal_incompatible_comparison"
        var unseenRefusals = Set(refusals.keys.filter { ($0 == lastRefusal) == isAboutBottom })
        let usesLegacyFilters = screen.readyButton == nil && screen.readyRow == nil
        let guideScroll = try screen.guidePage.map { try self.guideScroll(in: app, page: $0, language: language) }
        let guideTail = screen.guidePage.map { page in
            if language == "ko" { return page == 1 ? "읽을 수 있어요" : "조언을 하지 않아요" }
            return page == 1 ? "readable offline" : "investment advice"
        }
        var foundGuideTail = false

        func auditPass(_ pass: Int) throws {
            waitForStillScreen(app)
            unseenRefusals = unseenRefusals.filter { key in
                let row = app.descendants(matching: .any)["about-\(key)"].firstMatch
                guard row.exists, row.isHittable, let entry = refusals[key] else { return true }
                let expected = language == "ko" ? entry.ko : entry.en
                let label = row.label
                XCTAssertTrue(label.contains(expected.term), "\(config): title for \(key): \(label)")
                XCTAssertTrue(label.contains(expected.plain), "\(config): explanation for \(key): \(label)")
                return false
            }
            if let guideScroll, let guideTail {
                foundGuideTail = try textIsVisible(guideTail, language: language, in: app, frame: guideScroll.frame)
            }
            try audit(app, config, pass: pass, attempt: attempt, usesLegacyFilters: usesLegacyFilters,
                      usesTypedQuestionTopEdgeFilter: screen.name == "company-typed-none")
        }
        sleep(1)
        try auditPass(0)
        let swipes = guideScroll == nil ? screen.swipes : 5
        for pass in 1..<(swipes + 1) {
            if isAboutTop && unseenRefusals.isEmpty { break }
            if let guideScroll {
                if foundGuideTail { break }
                dragUp(in: guideScroll)
            } else if isAboutTop {
                dragUp(in: app.windows.firstMatch)
            } else {
                app.swipeUp()
            }
            // Auditing while a list glides measures blurred text.
            sleep(2)
            try auditPass(pass)
        }
        XCTAssertTrue(unseenRefusals.isEmpty, "\(config): did not reach \(unseenRefusals.sorted())")
        if let guideTail {
            XCTAssertTrue(foundGuideTail, "\(config): missing the end of the guide copy: \(guideTail)")
        }
    }

    @MainActor private func dragUp(in viewport: XCUIElement) {
        let start = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
        let end = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
    }

    @MainActor private func guideScroll(in app: XCUIApplication, page: Int, language: String) throws -> XCUIElement {
        let predicate = page == 1
            ? NSPredicate(format: "identifier == %@", "guide-scope")
            : NSPredicate(format: "label BEGINSWITH %@", language == "ko" ? "모든" : "Figures come")
        let tail = app.staticTexts.matching(predicate).firstMatch
        XCTAssertTrue(tail.waitForExistence(timeout: 10))
        return try XCTUnwrap(app.scrollViews.containing(predicate).allElementsBoundByIndex.min {
            $0.frame.height < $1.frame.height
        }, "Guide page \(page) text scroll view")
    }

    /// The accessibility frames stay at their initial positions as the guide scrolls.
    @MainActor private func textIsVisible(_ tail: String, language: String, in app: XCUIApplication,
                                          frame: CGRect) throws -> Bool {
        let pixels = try XCTUnwrap(app.screenshot().image.cgImage)
        let window = app.frame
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
        let text = lines.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        func letters(_ text: String) -> String { String(text.lowercased().filter(\.isLetter)) }
        return letters(text).contains(letters(tail))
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
                                  usesTypedQuestionTopEdgeFilter: Bool) throws {
        if let folder = ProcessInfo.processInfo.environment["FOOTNOTE_AUDIT_SHOTS"] {
            let suffix = attempt == 1 ? "" : "-retry"
            let file = "\(folder)/\(config.replacingOccurrences(of: " ", with: "-"))-\(pass)\(suffix).png"
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: file))
        }
        let allBars = (app.navigationBars.allElementsBoundByIndex + app.tabBars.allElementsBoundByIndex
            + app.toolbars.allElementsBoundByIndex).map(\.frame)
        let window = app.windows.firstMatch.frame
        // iOS 27 reports one toolbar element that spans the whole window; only the real bars
        // (a strip at the top or bottom) count, or every element would pass as "under a bar".
        let bars = allBars.filter { $0.height < window.height / 4 }
        // The iPad split view: the sidebar floats over the content column (its bar starts at the
        // leading edge and is narrower than a third of the window).
        let sidebar = bars.first { $0.minX == 0 && $0.width < window.width / 3 }
            .map { CGRect(x: 0, y: 0, width: $0.width, height: window.height) }
        // The quarter report's investor event row (I11), for the `bottom-edge` filter.
        let investorRow = app.descendants(matching: .any)["investor-event"].firstMatch
        let investorEvent = investorRow.exists ? investorRow.frame : nil
        if recording { print("BARS|\(config) #\(pass): \(bars.map(\.integral)) window=\(window.integral)") }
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
        // The company preview and the About scroll edge can produce findings without
        // an element. Keep the viewport for visual review alongside the growth checks.
        let showsCompanyPreview = config.hasPrefix("guide-page-1 ") && !config.hasSuffix(" AX")
        let aboutScrolled = config.hasPrefix("about ") && pass > 0
        let aboutBottom = config.hasPrefix("about-bottom ")
        let unlocatedClipping = issue.auditType == .textClipped && (showsCompanyPreview || aboutScrolled || aboutBottom)
        let unlocatedGrowth = issue.auditType == .dynamicType && (config.hasPrefix("about ") || aboutBottom)
        // The muted caption meets contrast in the scaled preview. The operating-profit
        // label and value sit below its crop in the bundled fixture.
        let koreanCompanyPreview = config == "guide-page-1 ko" || config == "guide-page-1 ko dark"
        let previewContrast = koreanCompanyPreview && issue.auditType == .contrast
            && ["최근 실적", "영업이익", "12조 1,661억원"].contains(element?.label ?? "")
        if (element == nil && (unlocatedClipping || unlocatedGrowth)) || previewContrast {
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
        if let reason = Self.falsePositive(issue, element: element, bars: bars, sidebar: sidebar, window: window,
                                             investorEvent: investorEvent, afterSwipe: usesLegacyFilters && pass > 0,
                                             allowsUnlocatedIssue: usesLegacyFilters, usesTypedQuestionTopEdgeFilter: usesTypedQuestionTopEdgeFilter) {
            // Issues without an element are always printed, so a log shows them.
            if self.recording || element == nil { print("FILTERED|\(reason)|" + where_) }
            return true
        }
        if self.recording {
            let frame = element.map { "\($0.frame.integral)" } ?? "-"
            print("AUDIT|" + where_ + " frame=\(frame) · \(issue.detailedDescription)")
            return true
        }
        XCTFail(where_)
        return true
    }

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
            // sizes: each shows in full on one line in every iPad audit screenshot.
            if let sidebar, sidebar.contains(frame),
               ["내 회사", "공시", "찾기", "My companies", "Filings", "Find"].contains(element.label) { return "sidebar-label" }
            // After a swipe, text near the end of a list (`금액은 줄여서 보여 줘요.`, `2 notices`,
            // `See every filing on DART`) is reported clipped at a frame that does not match
            // where it is drawn; the pass's screenshot shows it in full. Only the first pass of
            // each screen checks text clipping, at every text size.
            if afterSwipe, element.elementType == .staticText { return "scrolled-text" }
            // The Companies tab's system search field (`.searchable`, D98): its placeholder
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

/// Launching the app on an edited copy of the FootnoteKit fixture.
enum AuditFixture {
    /// Sets the appearance (put back to light after the test) and turns an iPad to landscape,
    /// where the split view shows all three columns.
    @MainActor static func prepareDevice(dark: Bool = false, for test: XCTestCase) {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        if dark { test.addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light } }
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    @MainActor static func launch(
        _ route: String?, language: String?, size: String? = nil, bundle: String, arguments extra: [String] = [],
        guidePage: Int? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        // `-language` pins the stored language for the whole run (the argument domain wins
        // over what the app saves), so a launch that tests the switch passes nil.
        var arguments = ["-FootnoteBundle", bundle]
        if let guidePage {
            arguments += ["-FootnoteResetGuide", "-FootnoteGuidePage", String(guidePage)]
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

    static func glossaryBundle(for test: XCTestCase, includingRefusals: Bool = false) throws -> String {
        let refusals = includingRefusals ? try approvedRefusalsSQL() : ""
        return try edited(for: test, """
            UPDATE glossary SET term_key = 'metric_' || term_key;
            INSERT INTO glossary (term_key, lang, term, plain, formal) VALUES
              ('category_dividend', 'ko', '배당', '시험용 배당 설명이에요.', NULL),
              ('category_dividend', 'en', 'Dividend', 'A test entry about dividends.', NULL);
            \(refusals)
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
