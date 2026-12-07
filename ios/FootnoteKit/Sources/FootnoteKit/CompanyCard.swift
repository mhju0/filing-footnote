import Foundation

/// One 내 회사 card (D137, simple5 `companyCard`): a followed company's newest annual
/// revenue and operating income, each against the year before, and how many of its filings
/// are new. The figures are the answers' own rows, so a card never disagrees with the
/// company page.
public struct CompanyCard: Sendable, Hashable, Identifiable {
    public let company: Company
    /// The newest annual report's figures; nil when the company has no annual report.
    public let figures: AnswerFigures?
    /// Filings that count as new by `Freshness`.
    public let newFilings: Int

    public var id: String { company.id }

    public var revenue: AnswerFigureRow? { figures?.rows.first { $0.metric == .revenue } }
    public var operatingIncome: AnswerFigureRow? { figures?.rows.first { $0.metric == .operatingIncome } }

    public var fiscalYear: Int? {
        if case .year(let year)? = figures?.span { year } else { nil }
    }

    /// One card per id, in the order given; an id the bundle does not hold is skipped.
    public static func cards(store: BundleStore, followed ids: [String]) -> [CompanyCard] {
        let counts = NewsSections.newCounts(store.filings, dataAsOf: store.meta.dataAsOf)
        return ids.compactMap { id -> CompanyCard? in
            guard let company = store.company(id: id) else { return nil }
            return CompanyCard(
                company: company, figures: CompanyAnswerer.annualCardFigures(store: store, companyID: id),
                newFilings: counts[id] ?? 0)
        }
    }

    /// Which year the figures cover, in words: `작년` for the year before the data date when
    /// the fiscal year ends in December, `2024년` for an older one, `2025 회계연도` otherwise.
    public func yearLabel(dataAsOf: CivilDate, _ language: Language) -> String? {
        guard let fiscalYear else { return nil }
        if company.fiscalYearEnd == "12-31" {
            if fiscalYear == dataAsOf.year - 1 { return language == .ko ? "작년" : "Last year" }
            return language == .ko ? "\(fiscalYear)년" : "\(fiscalYear)"
        }
        return language == .ko ? "\(fiscalYear) 회계연도" : "Fiscal \(fiscalYear)"
    }
}

extension AnswerFigureRow {
    /// True when the figure moved from a profit (or zero) to a loss. The card says so in
    /// words instead of a percentage (simple5 `chg`).
    public var turnedToLoss: Bool {
        guard case .result? = change, let current, let prior else { return false }
        return current.value < 0 && prior.value >= 0
    }
}
