import Foundation
import Testing
@testable import FootnoteKit

@Suite("Filing feed")
struct FilingFeedTests {
    let store: BundleStore
    init() throws { store = try BundleStore(contentsOf: Support.fixtureURL) }

    func filing(_ id: String, _ company: String, _ on: String, _ category: FilingCategory = .earnings) -> Filing {
        Filing(id: id, companyID: company, kind: .event, category: category, form: "", secItems: nil,
               titleOriginal: "", filedOn: Support.date(on), periodLabel: nil, sourceURL: "",
               isCorrected: false, sourceTextSHA256: "")
    }

    @Test func defaultScopeFollowsTheFollowedCount() {
        #expect(FilingScope.effective(chosen: nil, followedCount: 2) == .followed)
        #expect(FilingScope.effective(chosen: .all, followedCount: 2) == .all)
        #expect(FilingScope.effective(chosen: nil, followedCount: 0) == .all)
        #expect(FilingScope.effective(chosen: .followed, followedCount: 0) == .all)
    }

    @Test func poolFollowsScopeAndNewestFirst() {
        let everyone = FilingFeed.pool(store: store, scope: .all, followed: [])
        #expect(everyone.count == store.filings.filter { f in store.companies.contains { $0.id == f.companyID } }.count)
        #expect(everyone.map(\.filedOn) == everyone.map(\.filedOn).sorted(by: >))
        let one = store.companies[0].id
        let mine = FilingFeed.pool(store: store, scope: .followed, followed: [one])
        #expect(!mine.isEmpty && mine.allSatisfy { $0.companyID == one })
        #expect(FilingFeed.pool(store: store, scope: .followed, followed: []).isEmpty)
    }

    @Test func groupNarrowsTheListButNotTheCounts() {
        let list = [filing("1", "a", "2026-11-18", .earnings), filing("2", "a", "2026-11-17", .dividend),
                    filing("3", "b", "2026-11-16", .buyback)]
        let feed = FilingFeed(filings: list, dataAsOf: Support.date("2026-11-18"), group: .holders)
        #expect(feed.group == .holders)
        #expect(feed.matches.map(\.id) == ["2", "3"])
        #expect(feed.counts.all == 3 && feed.counts.count(for: .results) == 1)
        #expect(feed.days.map(\.id) == ["2026-11-17", "2026-11-16"])
    }

    @Test func aGroupWithNoFilingsIsDropped() {
        let list = [filing("1", "a", "2026-11-18", .earnings)]
        let feed = FilingFeed(filings: list, dataAsOf: Support.date("2026-11-18"), group: .money)
        #expect(feed.group == nil && feed.matches.count == 1 && !feed.isEmpty)
        #expect(FilingFeed(filings: [], dataAsOf: Support.date("2026-11-18"), group: nil).isEmpty)
    }

    @Test func pagesAddFortyRows() {
        let list = (0..<95).map { filing(String(format: "f%03d", 95 - $0), "a", "2026-11-18") }
        let asOf = Support.date("2026-11-18")
        let first = FilingFeed(filings: list, dataAsOf: asOf, group: nil)
        #expect(first.shownCount == 40 && first.remaining == 55 && first.nextPage == 40)
        #expect(first.days.flatMap(\.companies).flatMap(\.filings).count == 40)
        let second = FilingFeed(filings: list, dataAsOf: asOf, group: nil, limit: 80)
        #expect(second.shownCount == 80 && second.remaining == 15 && second.nextPage == 15)
        let all = FilingFeed(filings: list, dataAsOf: asOf, group: nil, limit: 120)
        #expect(all.shownCount == 95 && all.remaining == 0 && all.nextPage == 0)
        #expect(FilingFeed(filings: list, dataAsOf: asOf, group: nil, limit: 0).shownCount == 40)
    }

    @Test func detailKeepsTheChosenFilingBelowTheRowsShown() {
        let list = (1...45).map { filing("f\($0)", "a", "2026-11-18") }
        let feed = FilingFeed(filings: list, dataAsOf: Support.date("2026-11-18"), group: nil)
        #expect(feed.shownCount == 40)
        #expect(feed.detail(chosen: "f45") == "f45")
        #expect(feed.detail(chosen: "gone") == "f1")
        #expect(feed.detail(chosen: nil) == "f1")
        #expect(FilingFeed(filings: [], dataAsOf: feed.dataAsOf, group: nil).detail(chosen: "f45") == nil)
    }
}
