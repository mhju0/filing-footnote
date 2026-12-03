import FootnoteKit
import SwiftUI

/// The split view's detail selection for the summary card: `summary:year` and
/// `summary:quarter` beside filing ids, for the company the sidebar shows. The card's rows
/// cannot use the reports' own filing ids: the periodic reports below list the same ones.
enum SummarySelection: String {
    case year
    case quarter

    private static let prefix = "summary:"

    var id: String { Self.prefix + rawValue }

    init?(_ id: String?) {
        guard let id, id.hasPrefix(Self.prefix) else { return nil }
        self.init(rawValue: String(id.dropFirst(Self.prefix.count)))
    }

    /// The screen the row opens: the annual revenue figure, or the quarter report.
    func route(_ summary: CompanySummary, companyID: String) -> Route? {
        switch self {
        case .year:
            guard let figures = summary.yearFigures, case .year(let fiscalYear) = figures.span else { return nil }
            return .figure(companyID, ReportedMetric.revenue.rawValue, fiscalYear)
        case .quarter:
            return summary.quarterFigures.map { .filing($0.filing.id) }
        }
    }
}

/// The company page's first card (owner pick 2026-11-26, design direction 1 B; D106): the
/// newest annual revenue against the year before, then the newest quarter's three figures
/// against the same quarter a year earlier, each with the filing it comes from. A missing
/// report or figure is said in words, never shown as zero.
struct CompanySummaryCard: View {
    @Environment(\.language) private var language
    @Environment(\.filingSelection) private var selection
    let summary: CompanySummary
    let companyID: String
    /// t2 (D104), on the year's figure when the card links it.
    var tip: FigureSourceTip?

    /// Above the figure on iPhone and iPad. On the Mac a popover above it covered the
    /// company's name, so it opens beside the figure, over the detail column.
    #if os(macOS)
    private static let tipAnchor: PopoverAttachmentAnchor? = .rect(.bounds)
    private static let tipEdge: Edge = .trailing
    #else
    private static let tipAnchor: PopoverAttachmentAnchor? = nil
    private static let tipEdge: Edge = .top
    #endif

    /// True when the card shows the year's figure as a link to its figure screen, where t2
    /// goes.
    static func linksYear(_ summary: CompanySummary, companyID: String) -> Bool {
        guard case .figures(let figures) = summary.year, figures.rows.first?.current != nil,
              case .year = figures.span else { return false }
        return SummarySelection.year.route(summary, companyID: companyID) != nil
    }

    var body: some View {
        Section {
            year
            quarter
        } header: {
            SectionTitle(language("최근 실적", "Latest results"))
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private var year: some View {
        switch summary.year {
        case .figures(let figures):
            if let row = figures.rows.first, row.current != nil, case .year = figures.span {
                // The tip goes on the label, as on the report rows (CompanyPageView).
                link(.year) {
                    YearHero(figures: figures, row: row)
                        .footnoteTip(tip, anchor: Self.tipAnchor, arrowEdge: Self.tipEdge)
                }
                .accessibilityIdentifier("summary-year")
            } else if let statement = figures.statement {
                statementRow(statement)
            }
        case .statement(let sentence):
            statementRow(sentence)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var quarter: some View {
        switch summary.quarter {
        case .figures(let figures):
            link(.quarter) { QuarterLines(figures: figures) }
                .accessibilityIdentifier("summary-quarter")
        case .statement(let sentence):
            statementRow(sentence)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func link<Label: View>(_ part: SummarySelection, @ViewBuilder label: () -> Label) -> some View {
        if let route = part.route(summary, companyID: companyID) {
            SelectableRow(value: part.id, selection: selection, route: route, identifier: "summary-\(part.rawValue)") {
                label()
            }
        }
    }

    private func statementRow(_ sentence: AnswerSentence) -> some View {
        Text(words: sentence.text(language))
            .font(.body)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
            .listRowBackground(Theme.surface)
    }
}

/// A note in place of a change, or one part of a source line, in the first of these that
/// fits: one line; two halves of about equal length (`작년 숫자가 0 이하라` / `증가율을 계산하지
/// 않아요`, `2026년` / `3분기 보고서 ·`); wrapped with its last words held together, when those
/// fit on a line; the two halves made smaller to fit, as `UnbrokenWords` does for a word
/// wider than the line. No layout leaves one or two words alone on the last line, and a
/// hyphenated word (`10-K`) never breaks at its hyphen. VoiceOver reads it as one text.
struct BalancedText: View {
    let text: String
    /// Halves at the last comma when there is one (`Annual report,` / `FY2025 ·`).
    var breaksAtComma = false

    var body: some View {
        let halves = Self.halves(text, atComma: breaksAtComma).map(Self.joiningHyphens)
        let held = Self.joiningHyphens(AskCopy.keepingTail(text))
        ViewThatFits(in: .horizontal) {
            Text(words: Self.joiningHyphens(text)).fixedSize()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(halves.enumerated()), id: \.offset) { _, half in
                    Text(words: half).fixedSize()
                }
            }
            // Fits when the held words fit: the wrapped text asks for no width of its own.
            ZStack(alignment: .topLeading) {
                Text(words: held.split(separator: " ").last.map(String.init) ?? held)
                    .fixedSize()
                    .hidden()
                Text(words: held)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            Text(words: halves.joined(separator: "\n"))
                .lineLimit(halves.count)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text.spokenSeparators))
    }

    /// `AskCopy.halves`, or with `atComma` the text cut after its last comma, so a title
    /// breaks where it reads (`Annual report,` / `FY2025 ·`, not `Annual` / `report, FY2025 ·`).
    static func halves(_ text: String, atComma: Bool) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        if atComma, let comma = words.dropLast().lastIndex(where: { $0.hasSuffix(",") }) {
            return [words[...comma].joined(separator: " "), words[(comma + 1)...].joined(separator: " ")]
        }
        return AskCopy.halves(text)
    }

    /// A WORD JOINER after each hyphen, so `(10-K)` wraps whole, not as `(10-` / `K)`. A
    /// hyphen already joined keeps its one joiner.
    nonisolated static func joiningHyphens(_ text: String) -> String {
        text.replacingOccurrences(of: "-(?!\u{2060})", with: "-\u{2060}", options: .regularExpression)
    }
}

/// The hero: the year's revenue rounded, the exact amount under it, the change from the
/// year before with its glyph, and the report it comes from.
private struct YearHero: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.language) private var language
    let figures: AnswerFigures
    let row: AnswerFigureRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(contextParts, id: \.self) { part in
                            Text(words: part)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    PhraseFlow(phrases: SummarySource.phrases(contextParts))
                }
            }
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .secondaryCaption()
            if let current = row.current {
                let headline = AskCopy.shortened(current, language)
                let exact = AskCopy.exact(current, language)
                BigValue(text: headline)
                if exact != headline {
                    UnbrokenNumbers(text: PageCopy.exactAmount(exact, language))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .secondaryCaption()
                }
            }
            switch row.change {
            case .result(let percent)?:
                PhraseLines(phrases: PageCopy.changeFromLastYearPhrases(percent, language))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            case .refusal(let refusal)?:
                Text(words: PageCopy.refusal(refusal, language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            case nil:
                EmptyView()
            }
            SummarySource(filing: figures.filing)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var contextParts: [String] {
        var parts = [row.metric.name(language), Formatting.period(figures.period.start, figures.period.end, language: language)]
        if let amount = row.current { parts.append(PageCopy.unitName(amount.unit, language)) }
        if let basis = PageCopy.basisName(figures.basis, language) { parts.append(basis) }
        return parts
    }

    private var context: String { contextParts.joined(separator: Copy.dot) }

    private var spoken: String {
        [context.spokenSeparators, AskCopy.spoken(row, language), SummarySource.spoken(figures.filing, language)]
            .joined(separator: ", ")
    }
}

/// The quarter: its heading, the fixed sentence that reads its revenue, then revenue,
/// operating income and net income, each with its change from the same quarter a year
/// earlier, and the report.
private struct QuarterLines: View {
    @Environment(\.language) private var language
    let figures: AnswerFigures

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(words: AskCopy.quarterHeading(figures, language))
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .secondaryCaption()
            if let statement = figures.statement {
                Text(words: statement.text(language))
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(figures.rows) { row in
                    SummaryFigureLine(row: row)
                }
            }
            SummarySource(filing: figures.filing)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        var parts = [AskCopy.quarterHeading(figures, language).spokenSeparators]
        if let statement = figures.statement { parts.append(statement.text(language)) }
        parts += figures.rows.map { AskCopy.spoken($0, language) }
        parts.append(SummarySource.spoken(figures.filing, language))
        return parts.joined(separator: ", ")
    }
}

/// One quarter figure: the name on the left, the rounded amount and its change on the
/// right; stacked at accessibility sizes. A note in place of a change takes the row's full
/// width under them.
private struct SummaryFigureLine: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var typeSize
    let row: AnswerFigureRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if typeSize.isAccessibilitySize {
                name
                value(alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    name
                    Spacer(minLength: 0)
                    value(alignment: .trailing)
                }
            }
            if let note {
                BalancedText(text: note)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// The text that stands in for a change the filing's figures cannot give.
    private var note: String? {
        guard row.current != nil, case .refusal? = row.change else { return nil }
        return AskCopy.change(row, language)
    }

    private var name: some View {
        Text(words: row.metric.name(language))
            .font(.subheadline)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func value(alignment: HorizontalAlignment) -> some View {
        let text: TextAlignment = alignment == .trailing ? .trailing : .leading
        return VStack(alignment: alignment, spacing: 0) {
            if let current = row.current {
                let amount = AskCopy.shortened(current, language)
                Text(words: amount)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .numberTransition(amount)
                    .multilineTextAlignment(text)
                    .fixedSize(horizontal: false, vertical: true)
                if case .result? = row.change, let change = AskCopy.change(row, language) {
                    Text(words: change)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(words: AskCopy.notInReport(language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The report a card row comes from: `출처 · 2026년 3분기 보고서 · 11월 16일 공시`.
struct SummarySource: View {
    @Environment(\.language) private var language
    let filing: Filing

    var body: some View {
        PhraseFlow(phrases: Self.phrases(Self.parts(filing, language)))
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Theme.muted)
            .secondaryCaption()
    }

    private static func parts(_ filing: Filing, _ language: Language) -> [String] {
        [AskCopy.source(language), Titles.title(for: filing, language: language),
         Copy.wrappingFiledOn(filing.filedOn, language)]
    }

    static func line(_ filing: Filing, _ language: Language) -> String {
        parts(filing, language).joined(separator: Copy.dot)
    }

    /// Parts joined by `·` as phrases for `PhraseFlow`: when the line does not fit, it
    /// breaks after a `·`, never inside a part (`2025 회계연도`, `11월 16일 공시`).
    static func phrases(_ parts: [String]) -> [String] {
        parts.enumerated().map { index, part in
            index < parts.count - 1 ? part + Copy.noBreak + "·" : part
        }
    }

    static func spoken(_ filing: Filing, _ language: Language) -> String {
        line(filing, language).spokenSeparators
    }
}

/// Phrases laid out like words: as many on a line as fit, a line break only between
/// phrases. A phrase wider than the line wraps between its own words as `BalancedText`
/// does, so it never leaves one or two words alone (`2026년` / `3분기 보고서 ·`).
private struct PhraseFlow: View {
    let phrases: [String]

    var body: some View {
        FlowLayout(spacing: 4, lineSpacing: 0) {
            ForEach(Array(phrases.enumerated()), id: \.offset) { _, phrase in
                BalancedText(text: phrase, breaksAtComma: true)
            }
        }
    }
}
