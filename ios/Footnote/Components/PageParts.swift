import FootnoteKit
import SwiftUI

/// The header of a filing or annual page (board 12A): tags and the filed date, then the
/// title. The corrected note sits under it when the filing was refiled.
struct PageHeader: View {
    @Environment(\.language) private var language
    let filing: Filing
    let dataAsOf: CivilDate
    let company: Company
    let source: SourceDetails

    var body: some View {
        FiledByBox(company: company)
        header
        if let url = source.url {
            SourceActions(regulator: company.regulator, url: url) {
                ShareLink(item: Copy.filingCitation(filing, company: company, source: source, url: url, language)) {
                    Text(words: language("출처 공유", "Share citation"))
                        .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("share-citation")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6, lineSpacing: 4) {
                TagView(text: filing.category.label(language), kind: .category, symbol: filing.category.symbol)
                if filing.isCorrected {
                    TagView(text: language("정정됨", "Corrected"), kind: .corrected)
                }
                if Freshness.isNew(filing, dataAsOf: dataAsOf) {
                    TagView(text: language("새 공시", "New"), kind: .new)
                }
                BalancedText(text: Copy.wrappingFiledOn(filing.filedOn, language))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
            }
            Text(words: Titles.title(for: filing, language: language))
                .font(.title.bold())
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if filing.isCorrected {
                Text(words: PageCopy.corrected(language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isHeader)
    }

    private var spoken: String {
        var parts = [FilingRow.spoken(filing, dataAsOf: dataAsOf, companyName: nil, language)]
        if filing.isCorrected { parts.append(PageCopy.corrected(language)) }
        return parts.joined(separator: ", ")
    }
}

/// Board 19, summary_in_review.
struct InReviewRow: View {
    @Environment(\.language) private var language
    let hasNumbers: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words: PageCopy.inReviewTitle(language))
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(words: PageCopy.inReviewBody(hasNumbers: hasNumbers, language))
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .combine)
    }
}

/// Approved sentences, one per line, in a Surface card.
struct SentenceRows: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(words: line)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.surface)
    }
}

/// A Tint note inside a list: the outlook banner, the annual one line.
struct TintNote: View {
    let text: String
    var emphasized = false

    var body: some View {
        Text(words: text)
            .font(emphasized ? .body.weight(.semibold) : .subheadline)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Theme.tint)
    }
}

/// A label and value row: the value on the right while label and value fit on one line,
/// else under the label, so a long label wraps instead of squeezing the value. Any
/// `details` lines go under the value; any `exact` lines appear under the row on a tap.
struct FactRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let label: String
    let value: String
    var details: [String] = []
    var tag: String?
    /// What VoiceOver reads; the visible text when nil.
    var spoken: String?
    /// The exact values behind a shortened amount, shown when the row is tapped.
    var exact: [String] = []
    /// VoiceOver spells the value character by character (receipt and accession numbers).
    var spellsOutValue = false
    /// The rows it stands with: the values go beside the labels in all of them or in none.
    var group: [FactRow] = []
    @State private var showsExact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    ZStack(alignment: .topLeading) {
                        // Laid out but not drawn, so the widest row decides for the group.
                        ForEach(Array(group.enumerated()), id: \.offset) { _, row in row.beside.hidden() }
                        beside
                    }
                    stacked
                }
            }
            if showsExact {
                ForEach(Array(exact.enumerated()), id: \.offset) { _, line in
                    UnbrokenNumbers(text: line)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 2)
        .frame(minHeight: Theme.minTarget)
        .contentShape(Rectangle())
        .onTapGesture {
            if !exact.isEmpty { Motion.perform(reduceMotion: reduceMotion) { showsExact.toggle() } }
        }
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    func grouped(with rows: [FactRow]) -> FactRow {
        var row = self
        row.group = rows
        return row
    }

    private var accessibilityText: Text {
        if let spoken { return Text(spoken) }
        let rest = (tag.map { [$0] } ?? []) + details
        let valueText = spellsOutValue ? Text(value).speechSpellsOutCharacters() : Text(value)
        return rest.reduce(Text(label + ", ") + valueText) { $0 + Text(", " + $1) }
    }

    private var beside: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            labelText
            Spacer(minLength: 12)
            valueColumn.fixedSize()
        }
    }

    private var valueColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            valueLine.multilineTextAlignment(.trailing)
            detailLines(.trailing)
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 2) {
            labelText
            valueLine
            detailLines(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var labelText: some View {
        Text(words: label)
            .font(.body)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func detailLines(_ alignment: TextAlignment) -> some View {
        ForEach(Array(details.enumerated()), id: \.offset) { _, line in
            Text(words: line)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var valueLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            // Amounts and receipt numbers wrap at spaces only, never inside a number.
            UnbrokenNumbers(text: value)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
            if let tag { TagView(text: tag, kind: .corrected) }
        }
    }
}

/// A section header: Muted, which the accessibility audit measures above the contrast
/// threshold on Background, where the system's header grey only nearly passed; Korean wraps
/// between words.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(words: text).foregroundStyle(Theme.muted)
    }
}

/// A section footer in the muted footnote style.
struct SectionNote: View {
    let text: String

    var body: some View {
        Text(words: text)
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            // A Mac list cuts a section footer to one line unless told otherwise (2026-11-26
            // review, issue 6).
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// The space under a section's footer: on iPhone and iPad a list puts none between it and
    /// the next heading.
    func spacedFooter() -> some View {
        #if os(iOS)
        padding(.bottom, 16)
        #else
        footerWithoutLine()
        #endif
    }

    /// A Mac list draws a line under a section's footer, as if it were one more row.
    func footerWithoutLine() -> some View {
        #if os(macOS)
        listRowSeparator(.hidden, edges: .bottom)
        #else
        self
        #endif
    }

    /// A disclosure group drawn as one button the width of the row. On the Mac the chevron
    /// sits inside the row, in line with the rows around it rather than out in the margin
    /// (2026-11-26 review, issue 14). On iPhone and iPad it stays at the trailing edge where
    /// the system draws it; the system group in a list makes the chevron a separate button
    /// with no label, about ten by fourteen points (D106, accessibility audit).
    func rowDisclosure() -> some View {
        disclosureGroupStyle(InsetDisclosureStyle())
    }
}

private struct InsetDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        InsetDisclosure(configuration: configuration)
    }
}

private struct InsetDisclosure: View {
    @Environment(\.language) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let configuration: DisclosureGroupStyleConfiguration

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Motion.perform(reduceMotion: reduceMotion) { configuration.isExpanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    #if os(macOS)
                    chevron
                    configuration.label
                    Spacer(minLength: 0)
                    #else
                    configuration.label
                    Spacer(minLength: 0)
                    chevron
                    #endif
                }
                .frame(minHeight: Theme.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(configuration.isExpanded ? language("펼침", "Expanded") : language("접힘", "Collapsed"))
            if configuration.isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    configuration.content
                }
                .padding(.bottom, 4)
            }
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
            .accessibilityHidden(true)
    }
}

struct SourceSection: View {
    @Environment(\.language) private var language
    let source: SourceDetails
    let filing: Filing
    let company: Company
    var linkTitle: String?

    var body: some View {
        Section {
            FactRow(label: PageCopy.filed(language), value: Formatting.fullDate(source.filedOn, language: language))
            if let url = source.url {
                ExternalLinkRow(
                    title: linkTitle ?? Copy.openOriginal(source.regulator, language),
                    url: url,
                    showsNetworkNote: true)
                    .listRowBackground(Theme.surface)
                    .accessibilityIdentifier("open-original")
                ShareLink(item: Copy.filingCitation(filing, company: company, source: source, url: url, language)) {
                    HStack(spacing: 12) {
                        Text(words: language("공시 출처 공유", "Share filing citation"))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Image(systemName: "square.and.arrow.up").accessibilityHidden(true)
                    }
                    .foregroundStyle(Theme.pine)
                    .frame(minHeight: Theme.minTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("share-citation")
            }
            FilingDetailsRow(source: source)
        } header: {
            SectionTitle(PageCopy.original(language))
        }
    }
}

struct FilingDetailsRow: View {
    @Environment(\.language) private var language
    let source: SourceDetails

    var body: some View {
        DisclosureGroup {
            FactRow(label: PageCopy.form(language), value: source.form)
            FactRow(label: PageCopy.receiptNumber(source.regulator, language), value: source.receiptNumber,
                    spellsOutValue: true)
        } label: {
            Text(words: language("공시 정보", "Filing details"))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: Theme.minTarget, alignment: .leading)
        }
        .rowDisclosure()
        .tint(Theme.pine)
        .listRowBackground(Theme.surface)
        .accessibilityIdentifier("source-details")
    }
}

/// Keeps the period and unit together while allowing each its own line at larger sizes.
struct FigurePeriodCaption<Figure: CitableFigure>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.language) private var language
    let figure: Figure

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: Formatting.period(figure.periodStart, figure.periodEnd, language: language))
                    Text(verbatim: PageCopy.unitName(figure.unit, language))
                }
            } else {
                Text(words: Copy.figurePeriodAndUnit(figure, language))
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
}
