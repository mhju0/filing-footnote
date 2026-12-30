import FootnoteKit
import SwiftUI

/// The summary lines, each with its source sentence behind a disclosure (D101), closed by
/// default. The sentence itself opens it, with a small "출처 / Source" mark and a chevron at
/// its trailing edge (D129, UX-11), or under it at the accessibility sizes. A line without a
/// source row shows only the line, and
/// lines without any source look as `SentenceRows` does. `expanded` holds the open lines'
/// indices, so the section header's "show all" control can open every one.
struct SourcedSentenceRows: View {
    let lines: [SummaryLine]
    let filing: Filing
    @Binding var expanded: Set<Int>

    var body: some View {
        if lines.allSatisfy({ $0.source == nil }) {
            SentenceRows(lines: lines.map(\.text))
        } else {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                SourcedSentenceRow(line: line, filing: filing, isExpanded: binding(index))
            }
        }
    }

    private func binding(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(index) },
            set: { if $0 { expanded.insert(index) } else { expanded.remove(index) } })
    }

    /// The lines open at launch. Debug builds only: `-FootnoteSources open` starts every
    /// disclosure open, so the screenshot script can capture the excerpts.
    nonisolated static func initiallyExpanded(_ sources: [LineSource?]) -> Set<Int> {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-FootnoteSources"), index + 1 < arguments.count,
              arguments[index + 1] == "open"
        else { return [] }
        return sourcedIndices(sources)
        #else
        return []
        #endif
    }

    /// The indices of the lines that have a source, given each line's source.
    nonisolated static func sourcedIndices(_ sources: [LineSource?]) -> Set<Int> {
        Set(sources.indices.filter { sources[$0] != nil })
    }
}

/// The sentences section's header: its title, and, when two or more lines have a source,
/// one control that opens or closes them all (D129).
struct SourcedSentencesHeader: View {
    @Environment(\.language) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let lines: [SummaryLine]
    @Binding var expanded: Set<Int>

    private var sourced: Set<Int> { SourcedSentenceRows.sourcedIndices(lines.map(\.source)) }
    private var allOpen: Bool { !sourced.isEmpty && sourced.isSubset(of: expanded) }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            SectionTitle(title)
            if sourced.count > 1 {
                Spacer(minLength: 8)
                Button {
                    Motion.perform(reduceMotion: reduceMotion) { expanded = allOpen ? [] : sourced }
                } label: {
                    Text(words: SourceCopy.toggleAll(open: allOpen, language))
                        .font(.footnote)
                        .foregroundStyle(Theme.pine)
                        .textCase(nil)
                        .multilineTextAlignment(.trailing)
                        .frame(minHeight: Theme.minTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sources-toggle")
            }
        }
    }
}

private struct SourcedSentenceRow: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let line: SummaryLine
    let filing: Filing
    @Binding var isExpanded: Bool

    var body: some View {
        // Beside the mark, a sentence at the accessibility sizes had half the card.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 20))
        VStack(alignment: .leading, spacing: 8) {
            if let source = line.source {
                Button {
                    Motion.perform(reduceMotion: reduceMotion) { isExpanded.toggle() }
                } label: {
                    layout {
                        sentence.frame(maxWidth: .infinity, alignment: .leading)
                        mark
                    }
                    .frame(minHeight: Theme.minTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(line.text))
                .accessibilityValue(SourceCopy.disclosure(count: source.count, language) + ", "
                    + (isExpanded ? language("펼침", "Expanded") : language("접힘", "Collapsed")))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("source-sentence")
                if isExpanded {
                    SourceExcerpt(source: source, filing: filing)
                        .padding(.bottom, 6)
                }
            } else {
                sentence.padding(.vertical, 6)
            }
        }
        .listRowBackground(Theme.surface)
    }

    private var sentence: some View {
        Text(words: line.text)
            .font(.body)
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// "출처 / Source" and a chevron that turns over as the excerpt opens.
    private var mark: some View {
        HStack(spacing: 3) {
            Text(SourceCopy.mark(language))
                .font(.footnote)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.semibold))
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
        }
        .foregroundStyle(Theme.muted)
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// The verbatim excerpt in the filing's language, under the language and the filing's name.
private struct SourceExcerpt: View {
    @Environment(\.language) private var language
    let source: LineSource
    let filing: Filing

    var body: some View {
        switch source {
        case .template:
            Text(words: SourceCopy.template(language))
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .excerpts(let excerpts, let excerptLanguage):
            let caption = SourceCopy.caption(
                excerptLanguage: excerptLanguage,
                filingName: Titles.title(for: filing, language: excerptLanguage), language)
            VStack(alignment: .leading, spacing: 8) {
                Text(words: caption)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(excerpts.enumerated()), id: \.offset) { _, excerpt in
                    Text(verbatim: excerpt.withLastWordHeld.keepingWords)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) {
                            // A quotation rule: the text below is the filing's own wording.
                            Rectangle().fill(Theme.muted.opacity(0.5)).frame(width: 2)
                        }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spoken(caption: caption, excerpts: excerpts, excerptLanguage)))
        }
    }

    /// The caption, then each excerpt tagged with its language so VoiceOver reads it in that
    /// language's voice.
    private func spoken(caption: String, excerpts: [String], _ excerptLanguage: Language) -> AttributedString {
        var text = AttributedString(caption.spokenSeparators + ". ")
        for excerpt in excerpts {
            var part = AttributedString(excerpt + " ")
            part.languageIdentifier = excerptLanguage.rawValue
            text += part
        }
        return text
    }
}

private extension String {
    /// A no-break space before the last word, so the excerpt never ends on a lone word.
    var withLastWordHeld: String {
        guard let space = lastIndex(of: " ") else { return self }
        return replacingCharacters(in: space...space, with: "\u{00A0}")
    }
}

private extension LineSource {
    var count: Int {
        if case .excerpts(let excerpts, _) = self { excerpts.count } else { 1 }
    }
}
