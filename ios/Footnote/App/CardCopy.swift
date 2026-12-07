import FootnoteKit
import Foundation

/// The words on a 내 회사 card (D137, simple5 `companyCard` and `chg`). Figures and
/// percentages come from the answers' own rows and `Formatting`; nothing is rounded again.
enum CardCopy {
    /// `작년 매출` / `Revenue · Last year`.
    static func figureLabel(_ row: AnswerFigureRow, year: String?, _ language: Language) -> String {
        let metric = row.metric.name(language)
        guard let year else { return metric }
        return language("\(year) \(metric)", "\(metric)\(Copy.dot)\(year)")
    }

    /// The line under an amount: `▲ 16.20% 늘었어요`, the move into a loss in words, or why
    /// there is no change. Nil when the figure itself is missing.
    static func change(_ row: AnswerFigureRow, _ language: Language) -> String? {
        guard row.current != nil else { return nil }
        if row.turnedToLoss { return language("손실로 바뀜", "Now a loss") }
        return AskCopy.change(row, language)
    }

    /// The same change as VoiceOver reads it, in words and without the glyph.
    static func spokenChange(_ row: AnswerFigureRow, _ language: Language) -> String? {
        guard row.current != nil else { return nil }
        if row.turnedToLoss { return language("이익에서 손실로 바뀌었어요", "Went from a profit to a loss") }
        switch row.change {
        case .result(let percent)?: return Formatting.percentChangeSpoken(percent, language: language)
        case .refusal(let refusal)?: return PageCopy.refusal(refusal, language)
        case nil: return nil
        }
    }

    /// One figure as VoiceOver reads it: label, amount, change.
    static func spoken(_ row: AnswerFigureRow, year: String?, _ language: Language) -> String {
        var parts = [figureLabel(row, year: year, language)]
        if let current = row.current {
            parts.append(AskCopy.shortened(current, language).spokenSeparators)
            if let change = spokenChange(row, language) { parts.append(change) }
        } else {
            parts.append(AskCopy.notInReport(language))
        }
        return parts.joined(separator: ", ")
    }

    /// `새 공시 3건` / `3 new filings`.
    static func newFilings(_ count: Int, _ language: Language) -> String {
        language("새 공시 \(count)건", count == 1 ? "1 new filing" : "\(count) new filings")
    }

    /// One card for VoiceOver: name and origin, revenue, operating income, new filings.
    static func spoken(_ card: CompanyCard, dataAsOf: CivilDate, _ language: Language) -> String {
        var parts = [card.company.spokenName(language)]
        let year = card.yearLabel(dataAsOf: dataAsOf, language)
        if let revenue = card.revenue { parts.append(spoken(revenue, year: year, language)) }
        if let income = card.operatingIncome { parts.append(spoken(income, year: year, language)) }
        if card.figures == nil { parts.append(language("연간 실적이 아직 없어요", "No annual results yet")) }
        if card.newFilings > 0 { parts.append(newFilings(card.newFilings, language)) }
        return parts.joined(separator: ". ")
    }

    /// Under the title: `3개 회사 · 이름을 누르면 자세히 볼 수 있어요`.
    static func subtitle(count: Int, _ language: Language) -> String {
        language("\(count)개 회사 · 이름을 누르면 자세히 볼 수 있어요",
                 "\(count) \(count == 1 ? "company" : "companies") · tap one for details")
    }
}
