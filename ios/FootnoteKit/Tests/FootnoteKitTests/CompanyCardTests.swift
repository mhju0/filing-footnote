import Foundation
import Testing
@testable import FootnoteKit

@Suite("Company cards")
struct CompanyCardTests {
    let store: BundleStore

    init() throws {
        store = try BundleStore(contentsOf: Support.fixtureURL)
    }

    @Test func cardsFollowTheOrderGivenAndSkipUnknownIDs() {
        let ids = [CompanyQuestionsTests.apple, "nope", CompanyQuestionsTests.samsung]
        let cards = CompanyCard.cards(store: store, followed: ids)
        #expect(cards.map(\.id) == [CompanyQuestionsTests.apple, CompanyQuestionsTests.samsung])
    }

    @Test func aCardHoldsRevenueThenOperatingIncomeFromTheAnswersOwnRows() throws {
        let card = try #require(CompanyCard.cards(store: store, followed: [CompanyQuestionsTests.samsung]).first)
        let summary = try #require(CompanyAnswerer.summary(store: store, companyID: CompanyQuestionsTests.samsung))
        #expect(card.figures?.rows.map(\.metric) == [.revenue, .operatingIncome])
        #expect(card.revenue == summary.yearFigures?.rows.first)
        #expect(card.revenue?.current?.value == Support.decimal("300870903000000"))
        #expect(card.revenue?.change == .result(Support.decimal("16.20")))
    }

    @Test func newFilingsUseTheFreshnessRule() throws {
        let expected = NewsSections.newCounts(store.filings, dataAsOf: store.meta.dataAsOf)
        for company in store.companies {
            let card = try #require(CompanyCard.cards(store: store, followed: [company.id]).first)
            #expect(card.newFilings == expected[company.id, default: 0])
        }
    }

    @Test func yearLabelNamesTheYear() throws {
        let card = try #require(CompanyCard.cards(store: store, followed: [CompanyQuestionsTests.samsung]).first)
        let fiscalYear = try #require(card.fiscalYear)
        let next = try #require(CivilDate(year: fiscalYear + 1, month: 6, day: 1))
        let later = try #require(CivilDate(year: fiscalYear + 2, month: 6, day: 1))
        #expect(card.yearLabel(dataAsOf: next, .ko) == "작년")
        #expect(card.yearLabel(dataAsOf: next, .en) == "Last year")
        #expect(card.yearLabel(dataAsOf: later, .ko) == "\(fiscalYear)년")
    }

    @Test func aMissingAnnualReportLeavesNoFigures() throws {
        let edited = try Support.editedFixture("""
            DELETE FROM figures WHERE company_id = '\(CompanyQuestionsTests.samsung)';
            """)
        let card = try #require(CompanyCard.cards(store: edited, followed: [CompanyQuestionsTests.samsung]).first)
        #expect(card.revenue?.current == nil)
    }

    @Test func aProfitThatBecomesALossIsFlagged() {
        func row(_ current: String, _ prior: String, change: Comparison<Decimal>) -> AnswerFigureRow {
            AnswerFigureRow(
                metric: .operatingIncome,
                current: AnswerAmount(value: Support.decimal(current), unit: "KRW", currency: "KRW"),
                prior: AnswerAmount(value: Support.decimal(prior), unit: "KRW", currency: "KRW"), change: change)
        }
        #expect(row("-5", "10", change: .result(Support.decimal("-150.00"))).turnedToLoss)
        #expect(!row("5", "10", change: .result(Support.decimal("-50.00"))).turnedToLoss)
        #expect(!row("-5", "-10", change: .result(Support.decimal("50.00"))).turnedToLoss)
    }
}
