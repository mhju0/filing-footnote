import Foundation
import Testing
@testable import FootnoteKit

@Suite("Filing groups")
struct FilingGroupsTests {
    let store: BundleStore
    init() throws { store = try BundleStore(contentsOf: Support.fixtureURL) }

    @Test func everyCategoryMapsToExactlyOneGroup() {
        for category in FilingCategory.allCases {
            let owners = FilingGroup.allCases.filter { $0.categories.contains(category) }
            #expect(owners.count == 1, "\(category)")
            #expect(FilingGroup(category: category) == owners.first)
        }
        #expect(FilingGroup.allCases.flatMap(\.categories).count == FilingCategory.allCases.count)
        #expect(FilingGroup(categoryKey: "something_new") == .other)
        #expect(FilingGroup(categoryKey: "unit_sales") == .results)
        #expect(FilingGroup(categoryKey: "shareholder_value") == .holders)
    }

    @Test func labels() {
        #expect(FilingGroup.other.label(.ko) == "해명·사고·소송")
        #expect(FilingGroup.people.label(.en) == "People")
    }

    func filing(_ id: String, _ company: String, _ on: String, _ category: FilingCategory = .earnings,
                kind: FilingKind = .event) -> Filing {
        Filing(id: id, companyID: company, kind: kind, category: category, form: "", secItems: nil,
               titleOriginal: "", filedOn: Support.date(on), periodLabel: nil, sourceURL: "",
               isCorrected: false, sourceTextSHA256: "")
    }

    @Test func countsPerGroupSkipEmptyGroups() {
        let list = [filing("1", "a", "2026-11-18", .earnings), filing("2", "a", "2026-11-18", .outlook),
                    filing("3", "b", "2026-11-17", .annual, kind: .annual), filing("4", "b", "2026-11-17", .legal)]
        let counts = FilingGroupCounts(list)
        #expect(counts.all == 4)
        #expect(counts.groups.map(\.group) == [.results, .reports, .other])
        #expect(counts.count(for: .results) == 2)
        #expect(counts.count(for: .money) == 0)
    }

    @Test func dayHeadingWeekdayAndRelativeWords() {
        let asOf = Support.date("2026-11-18")  // a Wednesday
        let today = DayHeading(date: asOf, dataAsOf: asOf)
        #expect(today.weekday == 3 && today.relative == .today)
        #expect(today.text(.ko) == "11월 18일 수요일 · 오늘")
        #expect(today.text(.en) == "Nov 18 Wed · today")
        let yesterday = DayHeading(date: Support.date("2026-11-17"), dataAsOf: asOf)
        #expect(yesterday.text(.ko) == "11월 17일 화요일 · 어제")
        let older = DayHeading(date: Support.date("2026-11-15"), dataAsOf: asOf)
        #expect(older.relative == nil && older.text(.ko) == "11월 15일 일요일")
        #expect(DayHeading(date: Support.date("2000-02-29"), dataAsOf: asOf).weekday == 2)
    }

    @Test func groupsDaysThenCompaniesByFirstAppearance() {
        let asOf = Support.date("2026-11-18")
        let list = [filing("1", "a", "2026-11-18"), filing("2", "b", "2026-11-18"), filing("3", "a", "2026-11-18"),
                    filing("4", "b", "2026-11-16"), filing("5", "a", "2026-11-16")]
        let sections = NewsSections.group(list, dataAsOf: asOf)
        #expect(sections.map(\.id) == ["2026-11-18", "2026-11-16"])
        #expect(sections[0].companies.map(\.companyID) == ["a", "b"])
        #expect(sections[0].companies[0].filings.map(\.id) == ["1", "3"])
        #expect(sections[1].companies.map(\.companyID) == ["b", "a"])
        #expect(sections[0].heading.relative == .today)
        #expect(NewsSections.group([], dataAsOf: asOf).isEmpty)
    }

    @Test func newCountsFollowFreshness() {
        let asOf = Support.date("2026-11-18")
        let list = [filing("1", "a", "2026-11-18"), filing("2", "a", "2026-11-12"), filing("3", "a", "2026-11-11"),
                    filing("4", "b", "2026-11-17", .annual, kind: .annual), filing("5", "b", "2026-11-01")]
        let counts = NewsSections.newCounts(list, dataAsOf: asOf)
        #expect(counts == ["a": 2])
    }

    @Test func fixtureFeedGroupsEverything() {
        let feed = store.newsFeed
        let sections = NewsSections.group(feed.allFilings, dataAsOf: feed.dataAsOf)
        #expect(sections.flatMap(\.companies).flatMap(\.filings).count == feed.allFilings.count)
        #expect(FilingGroupCounts(feed.allFilings).all == feed.allFilings.count)
    }
}
