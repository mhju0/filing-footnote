import Foundation
import SQLite3
import FootnoteKit
import SwiftUI
import Testing
@testable import Footnote

private final class TestBundle {}

private let fixtureURL = Bundle(for: TestBundle.self).url(forResource: "footnote", withExtension: "sqlite")!

@Suite("App bundle")
struct AppBundleTests {
    /// The copy phase put a data file in the app, and it opens.
    @Test func bundledDataFileOpens() throws {
        guard case .ready(let store, _) = Library.load(
            url: try #require(Bundle.main.url(forResource: "footnote", withExtension: "sqlite")),
            labels: .bundled, requireRelease: false)
        else {
            Issue.record("the bundled data file did not open")
            return
        }
        #expect(!store.companies.isEmpty)
    }

    /// A release build refuses a development bundle and shows the error screen instead.
    @Test func releaseGateRefusesADevelopmentBundle() {
        guard case .failed(let error) = Library.load(url: fixtureURL, labels: .bundled, requireRelease: true)
        else {
            Issue.record("a development bundle passed the release gate")
            return
        }
        #expect(error == .developmentBundle)
    }

    @Test func debugAcceptsADevelopmentBundle() {
        guard case .ready = Library.load(url: fixtureURL, labels: .bundled, requireRelease: false) else {
            Issue.record("a debug build refused the development bundle")
            return
        }
    }

    /// A release gate refuses a preview bundle unless the build is for TestFlight
    /// (`FOOTNOTE_CHANNEL=testflight`); this test build is the default appstore channel.
    @Test func releaseGateRefusesAPreviewBundleOutsideTestFlight() throws {
        #expect(!Library.allowsPreview)
        let preview = try FilingPageTests.edited("UPDATE build_meta SET allow_unapproved = 0, preview = 1;")
        guard case .failed(let error) = Library.load(url: preview, labels: .bundled, requireRelease: true) else {
            Issue.record("a preview bundle passed the appstore release gate")
            return
        }
        #expect(error == .previewBundle)
        guard case .ready = Library.load(url: preview, labels: .bundled, requireRelease: true,
                                         allowingPreview: true) else {
            Issue.record("a TestFlight build refused a preview bundle")
            return
        }
    }

    /// Every fact key in the bundled file has a Korean and an English name from the contract.
    @Test func everyFactHasALabel() throws {
        let labels = FactLabels.bundled
        #expect(!labels.isEmpty)
        for url in [fixtureURL, try #require(Bundle.main.url(forResource: "footnote", withExtension: "sqlite"))] {
            let store = try BundleStore(contentsOf: url)
            for fact in store.facts {
                #expect(labels.label(fact, .ko) != nil, "\(fact.origin)")
                #expect(labels.label(fact, .en) != nil, "\(fact.origin)")
            }
        }
    }

    /// One key, two decisions: the label follows the fact's origin, not its key.
    @Test func labelsFollowTheOrigin() throws {
        let store = try BundleStore(contentsOf: fixtureURL)
        let labels = FactLabels.bundled
        let disposal = try #require(store.facts.first { $0.origin == "opendart:tsstkDpDecsn.dp_dd" })
        let purchase = try #require(store.facts.first { $0.origin == "opendart:tsstkAqDecsn.aq_dd" })
        #expect(disposal.key == purchase.key)
        #expect(labels.label(disposal, .ko) != labels.label(purchase, .ko))
        #expect(labels.label(disposal, .ko) == "처분결정일")
    }
}

@Suite("Company directory")
struct CompanyDirectoryTests {
    @Test func ordersByNameWithinMarkets() throws {
        let url = try FilingPageTests.edited("""
            INSERT INTO companies VALUES
              ('kia', 'DART', '000270', '기아', 'Kia', 'KOSPI', 'KRW', '12-31', 3),
              ('hyundai', 'DART', '005380', '현대자동차', 'Hyundai Motor', 'KOSPI', 'KRW', '12-31', 4),
              ('amzn', 'SEC', 'AMZN', '아마존', 'Amazon', NULL, 'USD', '12-31', 5),
              ('msft', 'SEC', 'MSFT', '마이크로소프트', 'Microsoft', NULL, 'USD', '06-30', 6);
            INSERT INTO notices
              SELECT 'kia-notice', 'kia', category, title_original, '2026-11-16', source_url, 0
              FROM notices LIMIT 1;
            INSERT INTO notices
              SELECT 'hyundai-notice', 'hyundai', category, title_original, '2026-11-17', source_url, 0
              FROM notices LIMIT 1;
            """)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try BundleStore(contentsOf: url)
        #expect(CompanyOrder.companies(in: .dart, store: store, language: .ko).map(\.ticker)
                == ["000270", "005930", "005380"])
        #expect(CompanyOrder.companies(in: .sec, store: store, language: .en).map(\.ticker)
                == ["AMZN", "AAPL", "MSFT"])
    }
}

@Suite("Glossary index")
struct GlossaryIndexTests {
    @Test(arguments: [
        ("Revenue", "R"), ("éarnings", "E"), ("감사보고서", "ㄱ"), ("매출액", "ㅁ"),
        ("따로", "ㄸ"), ("영업이익", "ㅇ"), ("IR 행사", "I"), ("52주", "#"),
    ])
    func sectionInitial(term: String, expected: String) {
        #expect(Glossary.initial(of: term) == expected)
    }
}

@Suite("Copy")
struct CopyTests {
    @Test func noticesRow() {
        #expect(Copy.noticesRow(count: 7, .ko) == "안내 공시 7건")
        #expect(Copy.noticesRow(count: 7, .en) == "7 notices")
        #expect(Copy.noticesRow(count: 1, .en) == "1 notice")
    }

    @Test func endNote() {
        #expect(Copy.endNote(listed: 10, capped: true, .ko) == "최근 1년 공시 가운데 최근 10건이에요.")
        #expect(Copy.endNote(listed: 10, capped: true, .en) == "The 10 newest filings from the last 12 months.")
        #expect(Copy.endNote(listed: 9, capped: false, .ko) == "최근 1년 동안 낸 공시 9건을 모두 보여 줘요.")
        #expect(Copy.endNote(listed: 9, capped: false, .en) == "These are all 9 filings from the last 12 months.")
    }

    @Test func dataDate() throws {
        let date = try #require(CivilDate(iso: "2026-11-18"))
        #expect(Copy.dataDate(date, .ko) == "2026년 11월\u{00A0}18일까지 낸\u{00A0}공시")
        #expect(Copy.dataDate(date, .en) == "Filings up to Nov\u{00A0}18,\u{00A0}2026")
    }

    @Test @MainActor func followsPersistByCompanyID() throws {
        let suite = "footnote-following-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let following = FollowedCompanies(defaults: defaults)
        #expect(following.ids.isEmpty)
        following.toggle("dart:00126380")
        following.toggle("sec:0000320193")
        #expect(FollowedCompanies(defaults: defaults).ids == ["dart:00126380", "sec:0000320193"])
        // The order is the order they were followed in, not the id order.
        following.toggle("dart:00000001")
        #expect(FollowedCompanies(defaults: defaults).order == ["dart:00126380", "sec:0000320193", "dart:00000001"])
        following.toggle("dart:00000001")
        following.toggle("dart:00126380")
        #expect(FollowedCompanies(defaults: defaults).ids == ["sec:0000320193"])
    }

    @Test func citationsCarryTheSameFilingInBothLanguages() throws {
        let store = try BundleStore(contentsOf: fixtureURL)
        for id in ["dart:20261029800101", "sec:0000320193-26-000024"] {
            let page = try #require(FilingPage(store: store, filingID: id))
            let url = try #require(page.source.url)
            for language in Language.allCases {
                let lines = Copy.filingCitation(page.filing, company: page.company, source: page.source,
                                                url: url, language).components(separatedBy: "\n")
                #expect(lines.count == 3)
                #expect(lines[0].contains(Titles.name(of: page.company, language: language)))
                #expect(lines[0].contains(Titles.title(for: page.filing, language: language)))
                #expect(lines[1].contains(Formatting.fullDate(page.filing.filedOn, language: language)))
                #expect(lines[1].contains(page.source.receiptNumber))
                #expect(lines[2] == page.filing.sourceURL)
            }
        }
    }

    @Test func citationsDistinguishConsolidationBases() {
        for language in Language.allCases {
            #expect(Copy.citationBasis("consolidated", language) != Copy.citationBasis("consolidated_entity_total", language))
        }
    }

    @Test func figureCitationsKeepTheReportedAmountPeriodAndOriginal() throws {
        let store = try BundleStore(contentsOf: fixtureURL)
        func check(_ figure: some CitableFigure, companyID: String, filingID: String, restated: Bool) throws {
            let company = try #require(store.company(id: companyID))
            let filing = try #require(store.filing(id: filingID))
            for language in Language.allCases {
                let citation = Copy.figureCitation(figure, company: company, filing: filing, restated: restated, language)
                #expect(citation.contains(Titles.name(of: company, language: language)))
                #expect(citation.contains(figure.metric.name(language)))
                let unit = switch figure.unit {
                case "USD_PER_SHARE": language("USD/주", "USD per share")
                case "KRW_PER_SHARE": language("KRW/주", "KRW per share")
                default: figure.unit
                }
                #expect(citation.split(separator: "\n").contains(Substring(Formatting.number(figure.value) + " " + unit)))
                #expect(citation.contains(Formatting.fullDate(figure.periodStart, language: language)))
                #expect(citation.contains(Formatting.fullDate(figure.periodEnd, language: language)))
                #expect(citation.hasSuffix(filing.sourceURL))
                if restated { #expect(citation.contains(PageCopy.restatedTag(language))) }
            }
        }
        for figure in store.figures {
            try check(figure, companyID: figure.companyID, filingID: figure.filingID, restated: figure.isRestated)
        }
        for figure in store.quarterFigures {
            try check(figure, companyID: figure.companyID, filingID: figure.filingID, restated: false)
        }
    }

    /// Data date and preview copy approved in D91.
    @Test func dataFooterAndPreviewNote() throws {
        let date = try #require(CivilDate(iso: "2026-11-20"))
        #expect(Copy.dataFooter(date, .ko) == "자료 기준 2026년\u{00A0}11월\u{00A0}20일\u{00A0}· DART·SEC 공시")
        #expect(Copy.dataFooter(date, .en) == "Data as of Nov\u{00A0}20,\u{00A0}2026\u{00A0}· DART and SEC filings")
        #expect(Copy.previewNote(.ko) == "미리보기: 아직 승인되지 않은 요약은 빠져 있어요.")
        #expect(Copy.previewNote(.en) == "Preview: summaries not yet approved are left out.")
    }

    @Test func links() {
        #expect(Copy.allFilingsLink(.dart, .ko) == "DART에서 전체 공시 보기")
        #expect(Copy.allFilingsLink(.sec, .en) == "See every filing on SEC")
        #expect(Copy.openOriginal(.dart, .en) == "Open the original on DART")
    }

    @Test func revenueLineAndSpokenForm() throws {
        let store = try BundleStore(contentsOf: fixtureURL)
        let page = try #require(CompanyPage(store: store, companyID: "dart:00126380"))
        let report = try #require(page.periodicReports.first)
        #expect(Copy.revenueLine(report, currency: "KRW", .ko) == "매출 300조 8,709억원\u{00A0}· ▲\u{00A0}16.20% 늘었어요")
        #expect(Copy.revenueLine(report, currency: "KRW", .en) == "Revenue ₩300.87 trillion\u{00A0}· ▲\u{00A0}16.20% up")
        #expect(Copy.revenueSpoken(report, currency: "KRW", .en)
            == "Revenue for fiscal 2025, ₩300.87 trillion, increased 16.20 percent from the year before")
    }

    /// Apple's 52-week years end a day apart: the row notes it; Samsung's calendar years do not.
    @Test func fiscalYearEndsNote() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("weeks-\(UUID().uuidString).sqlite")
        try FileManager.default.copyItem(at: fixtureURL, to: url)
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, """
            INSERT INTO figures VALUES ('apple-revenue-2024', 'sec:0000320193',
              'sec:0000320193-25-000079', 'revenue', 2024, '2023-10-01', '2024-09-28',
              '391035000000', 'USD', 'USD', 'consolidated', 0,
              'RevenueFromContractWithCustomerExcludingAssessedTax')
            """, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let store = try BundleStore(contentsOf: url)
        let apple = try #require(CompanyPage(store: store, companyID: "sec:0000320193")?.periodicReports.first)
        #expect(Copy.fiscalYearEndsNote(apple, .ko) == "회계연도 마감일이 며칠 달라요.")
        #expect(Copy.fiscalYearEndsNote(apple, .en) == "The fiscal years end a few days apart.")
        let samsung = try #require(CompanyPage(store: store, companyID: "dart:00126380")?.periodicReports.first)
        #expect(Copy.fiscalYearEndsNote(samsung, .ko) == nil)

        // A 53-week prior year (2023-09-24 to 2024-09-28) against a 52-week year.
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "UPDATE figures SET period_start = '2023-09-24' WHERE id = 'apple-revenue-2024'",
                             nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let longer = try #require(CompanyPage(store: try BundleStore(contentsOf: url), companyID: "sec:0000320193")?
            .periodicReports.first)
        #expect(Copy.fiscalYearEndsNote(longer, .ko) == "한 해가 다른 해보다 한 주 길어요.")
        #expect(Copy.fiscalYearEndsNote(longer, .en) == "One of the years is a week longer.")
    }

    /// No em dash in any copy (antislop R-02).
    @Test func noEmDash() throws {
        let date = try #require(CivilDate(iso: "2026-11-18"))
        for language in Language.allCases {
            let strings = [
                Copy.dataDate(date, language), Copy.noticesRow(count: 3, language),
                Copy.noticesIntro(count: 3, since: date, dataAsOf: date, language),
                Copy.endNote(listed: 9, capped: false, language), Copy.endNote(listed: 10, capped: true, language),
                Copy.endNote(listed: 10, capped: true, earlier: 2, language), Copy.earlierNoticesRow(count: 3, language),
                Copy.earlierNoticesIntro(count: 3, before: date, language),
                Copy.allFilingsLink(.dart, language), Copy.openOriginal(.sec, language),
                Copy.filedOn(date, language), Copy.market(.dart, language),
            ]
            for string in strings { #expect(!string.contains("\u{2014}"), "\(string)") }
        }
    }

    /// The page copy has no em dash either, and every refusal has a title.
    @Test func pageCopyHasNoEmDash() {
        for language in Language.allCases {
            var strings = [
                PageCopy.inReviewBody(hasNumbers: true, language),
                PageCopy.inReviewBody(hasNumbers: false, language), PageCopy.corrected(language), PageCopy.outlookBanner(language),
                PageCopy.outlookWithoutFigures(language), PageCopy.howWritten(language),
                PageCopy.restatedNote(language), PageCopy.baseNotPositive(language), PageCopy.noFigure(language),
                PageCopy.growthFormula(language), PageCopy.marginFormula(language),
            ]
            for reason in RefusalReason.allCases {
                for detail in [RefusalDetail.periodEndMismatch, .nonpositiveBaseline] {
                    let refusal = Refusal(reason, detail)
                    strings.append(PageCopy.refusal(refusal, language))
                    if let body = PageCopy.refusalBody(refusal, language) { strings.append(body) }
                }
            }
            for string in strings {
                #expect(!string.isEmpty)
                #expect(!string.contains("\u{2014}"), "\(string)")
            }
        }
    }

    @Test func refusalCopy() {
        #expect(PageCopy.refusal(Refusal(.incompatibleComparison, .periodEndMismatch), .ko) == "두 숫자의 조건이 달라요")
        #expect(PageCopy.refusal(Refusal(.incompatibleComparison, .nonpositiveBaseline), .en)
            == "Last year was zero or below, so there is no growth rate")
        #expect(PageCopy.refusalBody(Refusal(.incompatibleComparison, .nonpositiveBaseline), .en) == nil)
    }
}

@Suite("Filing page")
struct FilingPageTests {
    /// A copy of the fixture after one SQL edit (the fixture's summaries are test data).
    static func edited(_ sql: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("edited-\(UUID().uuidString).sqlite")
        try FileManager.default.copyItem(at: fixtureURL, to: url)
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        #expect(result == SQLITE_OK, "\(String(cString: sqlite3_errmsg(db)))")
        return url
    }

    /// Roadmap I7: in a release-flag build, every sentence a page renders is an approved
    /// row, and a bundle holding any other review state does not open at all. A staged row
    /// cannot sit beside an approved one in a bundle that opens (BundleStore refuses it, the
    /// second half), so the first half seeds a filing approved in Korean only: Korean shows
    /// that line, English shows none.
    @Test func releaseBuildRendersApprovedSummariesOnly() throws {
        let seeded = "dart:20261029000539"
        let release = try Self.edited("""
            UPDATE build_meta SET allow_unapproved = 0;
            INSERT INTO filing_summaries VALUES
              ('\(seeded)', 'ko', 'summary', '회사는 자기주식을 사기로 했다고 밝혔어요.', NULL, NULL, 'approved', 'x');
            """)
        guard case .ready(let store, _) = Library.load(url: release, labels: .bundled, requireRelease: true) else {
            Issue.record("a release bundle did not open")
            return
        }
        let page = try #require(FilingPage(store: store, filingID: seeded))
        #expect(page.summaryLines(.ko) == ["회사는 자기주식을 사기로 했다고 밝혔어요."])
        #expect(page.summaryLines(.en).isEmpty)
        var rendered = 0
        for filing in store.filings {
            for language in Language.allCases {
                let lines: [String]
                if let annual = AnnualPage(store: store, filingID: filing.id) {
                    lines = ([.oneLine] + AnnualPage.sections).flatMap { annual.lines($0, language) }
                } else {
                    lines = FilingPage(store: store, filingID: filing.id)?.summaryLines(language) ?? []
                }
                let approved = store.summaries
                    .filter { $0.filingID == filing.id && $0.language == language }
                    .flatMap(\.lines)
                for line in lines { #expect(approved.contains(line)) }
                rendered += lines.count
            }
        }
        #expect(rendered > 0)

        let staged = try Self.edited("""
            UPDATE build_meta SET allow_unapproved = 0;
            PRAGMA ignore_check_constraints = ON;
            INSERT INTO filing_summaries VALUES
              ('dart:20261029000539', 'ko', 'summary', 'unreviewed line', NULL, NULL, 'staged', 'x');
            """)
        guard case .failed(let error) = Library.load(url: staged, labels: .bundled, requireRelease: true) else {
            Issue.record("a bundle with a staged summary opened")
            return
        }
        #expect(error == .invalidValue(table: "filing_summaries", column: "review_state", value: "staged"))
    }

    /// The launch wiring: a release build always calls `requireRelease`; a debug build only
    /// when asked. `Library.isDebugBuild` is the `#if DEBUG` constant fed into this.
    @Test func releaseBuildAlwaysRequiresARelease() {
        #expect(Library.requiresRelease(isDebugBuild: false, arguments: []))
        #expect(Library.requiresRelease(isDebugBuild: false, arguments: ["-FootnoteBundle", "/tmp/x.sqlite"]))
        #expect(!Library.requiresRelease(isDebugBuild: true, arguments: []))
        #expect(Library.requiresRelease(isDebugBuild: true, arguments: ["-FootnoteRequireRelease"]))
    }

    /// A number the plain names do not cover is named from the fact contract.
    @Test func contractNamesUnnamedFacts() {
        #expect(FactLabels.bundled.label(origin: "opendart:tsstkAqDecsn.aq_wtn_div_ostk_rt", .ko) != nil)
    }

    /// A restated prior-year revenue gets a note naming the year and this report.
    @Test func restatedNote() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("restated-\(UUID().uuidString).sqlite")
        try FileManager.default.copyItem(at: fixtureURL, to: url)
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, """
            UPDATE figures SET is_restated = 1
            WHERE company_id = 'dart:00126380' AND metric = 'revenue' AND fiscal_year = 2024
            """, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let store = try BundleStore(contentsOf: url)
        let report = try #require(CompanyPage(store: store, companyID: "dart:00126380")?.periodicReports.first)
        #expect(Copy.restatedNote(report, .ko) == "2024 회계연도 매출은 이 보고서가 정정한 값이에요.")
        #expect(Copy.restatedNote(report, .en) == "FY2024 revenue is as restated in this report.")
        let plain = try #require(CompanyPage(store: try BundleStore(contentsOf: fixtureURL), companyID: "dart:00126380"))
        #expect(Copy.restatedNote(plain.periodicReports[0], .ko) == nil)
    }

    @Test func endNoteWithNoFilings() {
        #expect(Copy.endNote(listed: 0, capped: false, .ko) == "최근 1년 동안 낸 공시가 없어요.")
        #expect(Copy.endNote(listed: 0, capped: false, .en) == "No filings in the last 12 months.")
    }

    /// D138: with earlier filings listed, the end note says the list holds every filing in the
    /// app, even when nothing falls in the last 12 months.
    @Test func endNoteWithEarlierFilings() throws {
        #expect(Copy.endNote(listed: 0, capped: false, earlier: 1, .ko)
            == "앱에 담긴 이 회사 공시를 모두 보여 줘요. 그보다 오래된 공시는 위\u{00A0}링크에서 볼 수 있어요.")
        #expect(Copy.endNote(listed: 10, capped: true, earlier: 3, .en)
            == "Every filing of this company in the app. Older ones are behind the link\u{00A0}above.")
        let before = try #require(CivilDate(iso: "2026-08-21"))
        #expect(Copy.earlierNoticesIntro(count: 7, before: before, .ko).hasSuffix("2026년\u{00A0}8월\u{00A0}21일 전에 낸 7건이에요."))
        #expect(Copy.earlierNoticesRow(count: 1, .en) == "1 earlier notice")
    }

    /// The notices intro names the year when the span starts in an earlier year.
    @Test func noticesIntroYear() throws {
        let since = try #require(CivilDate(iso: "2025-11-20"))
        let asOf = try #require(CivilDate(iso: "2026-11-19"))
        #expect(Copy.noticesIntro(count: 9, since: since, dataAsOf: asOf, .ko)
            .hasSuffix("2025년\u{00A0}11월\u{00A0}20일부터 낸 9건이에요."))
        #expect(Copy.noticesIntro(count: 9, since: since, dataAsOf: asOf, .en)
            .hasSuffix("9\u{00A0}since\u{00A0}Nov\u{00A0}20,\u{00A0}2025."))
    }
}

@Suite("Korean word wrapping")
struct KeepAllTests {
    @Test func joinsInsideHangulWordsOnly() {
        let joiner = "\u{2060}"
        #expect("11월 19일까지".keepingWords == "1\(joiner)1\(joiner)월 1\(joiner)9\(joiner)일\(joiner)까\(joiner)지")
        #expect("Revenue up 6.29%".keepingWords == "Revenue up 6.29%")
        #expect("2,545억원".keepingWords.replacingOccurrences(of: joiner, with: "") == "2,545억원")
    }
}

@Suite("Launch route")
struct LaunchRouteTests {
    @Test func filingRouteOpensCompanyThenFiling() throws {
        let route = try #require(LaunchRoute(argument: "filing=dart:00164742|dart:20261029000247"))
        #expect(route.companiesPath == [.company("dart:00164742"), .filing("dart:20261029000247")])
        #expect(route.sidebarItem == .find)
        #expect(route.tab == .find)
        #expect(route.findPath == route.companiesPath)
        #expect(route.filingID == "dart:20261029000247")
    }

    @Test func mineAndFindRoutesOpenTheirTabs() throws {
        let mine = try #require(LaunchRoute(argument: "mine"))
        #expect(mine.tab == .mine)
        #expect(mine.sidebarItem == .mine)
        #expect(mine.findPath.isEmpty)
        let find = try #require(LaunchRoute(argument: "find"))
        #expect(find.tab == .find)
        #expect(find.sidebarItem == .find)
    }

    /// The split view puts the filing, answer and figure in the detail column, so its content
    /// column holds only the company page (or its notices); the iPad drew them twice before.
    @Test func splitContentColumnHoldsOnlyTheCompany() throws {
        let company = Route.company("dart:00126380")
        let filing = try #require(LaunchRoute(argument: "filing=dart:00126380|dart:20260821000616"))
        #expect(filing.splitFindPath == [company])
        #expect(filing.filingID == "dart:20260821000616")
        let figure = try #require(LaunchRoute(argument: "figure=dart:00126380|revenue|2025"))
        #expect(figure.splitFindPath == [company])
        #expect(figure.detailPath == [.figure("dart:00126380", "revenue", 2025)])
        let ask = try #require(LaunchRoute(argument: "ask=dart:00126380|recent_trend"))
        #expect(ask.splitFindPath == [company])
        let notices = try #require(LaunchRoute(argument: "notices=dart:00126380"))
        #expect(notices.splitFindPath == [company, .companyFilings("dart:00126380")])
        let glossary = try #require(LaunchRoute(argument: "glossary=metric_revenue"))
        #expect(glossary.splitFindPath == [.glossary("metric_revenue")])
        #expect(try #require(LaunchRoute(argument: "find")).splitFindPath.isEmpty)
    }

    @Test func unknownKindIsIgnored() {
        #expect(LaunchRoute(argument: "settings") == nil)
    }
}

@MainActor
@Suite("iPad window shape")
struct WindowShapeTests {
    /// With the keyboard open, on iOS 27.2: iPad Pro 13-inch and iPad (A16), each way up.
    @Test(arguments: [
        (CGSize(width: 1032, height: 1376), CGFloat(32), CGFloat(403)),
        (CGSize(width: 820, height: 1180), CGFloat(32), CGFloat(337)),
        (CGSize(width: 1376, height: 1032), CGFloat(32), CGFloat(403)),
        (CGSize(width: 1180, height: 820), CGFloat(32), CGFloat(422)),
    ])
    func theKeyboardDoesNotTurnTheWindow(window: CGSize, top: CGFloat, keyboard: CGFloat) {
        let size = CGSize(width: window.width, height: window.height - top - keyboard)
        let safeArea = EdgeInsets(top: top, leading: 0, bottom: keyboard, trailing: 0)
        #expect(AppShell.isPortrait(size: size, safeArea: safeArea) == (window.height > window.width))
    }
}

@Suite("News and glossary")
struct NewsGlossaryAppTests {
    @Test func newsAndGlossaryRoutes() throws {
        let news = try #require(LaunchRoute(argument: "news=dart:20261029000247"))
        #expect(news.tab == .filings)
        #expect(news.newsPath == [.filing("dart:20261029000247")])
        #expect(news.sidebarItem == .filings)
        #expect(news.filingID == "dart:20261029000247")
        #expect(try #require(LaunchRoute(argument: "news")).newsPath.isEmpty)
        let glossary = try #require(LaunchRoute(argument: "glossary=metric_revenue"))
        #expect(glossary.tab == .find)
        #expect(glossary.sidebarItem == .find)
        #expect(glossary.findPath == [.glossary("metric_revenue")])
        #expect(glossary.glossaryFocus == "metric_revenue")
        #expect(glossary.filingID == nil)
        #expect(try #require(LaunchRoute(argument: "glossary")).glossaryFocus == nil)
    }

    /// The separator is held to the word before it, so no line starts with `·`; the only
    /// break opportunity is the ordinary space after it.
    @Test func dotStaysWithTheWordBeforeIt() throws {
        #expect(Copy.dot == "\u{00A0}· ")
        #expect(Copy.dot == Titles.separator)
        let company = try #require(try BundleStore(contentsOf: fixtureURL).companies.first)
        let line = PageCopy.figureContext(company, basis: "consolidated", fiscalYear: 2025, .ko)
        #expect(!line.contains(" ·"))
        #expect(line.contains("\u{00A0}· "))
    }

    /// VoiceOver hears a pause for each separator, not the dot.
    @Test func separatorsAreSpokenAsPauses() {
        #expect("삼성전자\u{00A0}· 연결 기준\u{00A0}· 2025 회계연도".spokenSeparators
            == "삼성전자, 연결 기준, 2025 회계연도")
        #expect("Revenue".spokenSeparators == "Revenue")
    }

    @Test func newsNoteCountsTheFilings() {
        #expect(Copy.glossaryLink("배당", .ko) == "용어 풀이: 배당")
    }
}

/// The 2026-11-26 UX review fixes and the owner's design picks of the same day.
@Suite("UX review copy")
struct ReviewCopyTests {
    /// Direction 9 B: the headline rounded as on the company page, the exact amount labelled.
    @Test func figureHeadlineIsRoundedAndTheExactAmountLabelled() throws {
        let store = try BundleStore(contentsOf: fixtureURL)
        let page = try #require(FigurePage(store: store, companyID: "dart:00126380", metric: .revenue, fiscalYear: 2025))
        let current = try #require(page.current)
        #expect(PageCopy.headline(current, .ko)
                == Formatting.amount(current.value, currency: current.currency ?? "KRW", language: .ko))
        #expect(PageCopy.headline(current, .ko) != PageCopy.exact(current, .ko))
        #expect(PageCopy.exactAmount("333조 6,059억 3,800만원", .ko) == "정확한 금액 333조 6,059억 3,800만원")
        #expect(PageCopy.exactAmount("₩333,605,938,000,000", .en) == "Exact amount ₩333,605,938,000,000")
    }

    /// Issue 6: the Mac says 선택하면 / Select, a touch screen 누르면 / Tap.
    @Test func captionsUseThePlatformVerb() {
        #if os(macOS)
        #expect(PageCopy.quarterNote(prior: nil, .ko) == "숫자를 선택하면 해당 기간과 금액을 볼 수 있어요.")
        #expect(PageCopy.amountsShortened(.en).hasSuffix("Select a figure to see the exact value."))
        #else
        #expect(PageCopy.quarterNote(prior: nil, .ko) == "숫자를 누르면 해당 기간과 금액을 볼 수 있어요.")
        #expect(PageCopy.amountsShortened(.en).hasSuffix("Tap a figure to see the exact value."))
        #endif
    }
}
