import FootnoteKit
import SwiftUI

/// 앱 정보 / About (D130, UX-05, UX-14, UX-19): how a summary is made, the data and its
/// build, what the app does not do, the refusal reasons, and the welcome again.
struct AboutView: View {
    @Environment(\.language) private var language
    @Environment(\.dismiss) private var dismiss
    @Environment(AboutModel.self) private var about
    let store: BundleStore

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: "Footnote")
                                .font(.largeTitle.weight(.bold))
                                .foregroundStyle(Theme.ink)
                                .accessibilityAddTraits(.isHeader)
                            HeldTailText(text: AboutCopy.tagline(language))
                                .foregroundStyle(Theme.muted)
                        }
                        .headerRow()
                    }
                    Section {
                        ProcessDiagram(steps: AboutCopy.steps)
                            .padding(.vertical, 8)
                            .listRowBackground(Theme.surface)
                    } header: {
                        SectionTitle(AboutCopy.processHeading(language)).accessibilityAddTraits(.isHeader)
                    } footer: {
                        SectionNote(text: AboutCopy.figuresNote(language)).spacedFooter()
                    }
                    dataSection
                    Section {
                        ForEach([AboutCopy.noAdvice(language), AboutCopy.offline(language)], id: \.self) { line in
                            Text(words: line)
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minHeight: Theme.minTarget, alignment: .leading)
                                .listRowBackground(Theme.surface)
                        }
                    } header: {
                        SectionTitle(AboutCopy.goodToKnowHeading(language)).accessibilityAddTraits(.isHeader)
                    }
                    let refusals = store.refusalExplanations(language: language)
                    if !refusals.isEmpty {
                        Section {
                            ForEach(refusals, id: \.termKey) { entry in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(words: entry.term)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Theme.ink)
                                    HeldTailText(text: entry.plain)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.muted)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 4)
                                .listRowBackground(Theme.surface)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("about-\(entry.termKey)")
                            }
                        } header: {
                            SectionTitle(AboutCopy.refusalsHeading(language)).accessibilityAddTraits(.isHeader)
                        }
                    }
                    // Owner pick q1 reopen A put this row at the end of the glossary; it moves here
                    // with the rest of the app's own information (D130).
                    Section {
                        LinkRow(title: GuideCopy.reopenRow(language)) { about.showGuide() }
                            .accessibilityIdentifier("guide-reopen")
                            .id(PageScroll.end)
                    }
                }
                .launchScroll(proxy)
            }
            .groupedScreen()
            .navigationTitle(AboutCopy.title(language))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AboutCopy.close(language)) { dismiss() }
                        .accessibilityIdentifier("about-close")
                }
            }
            .accessibilityIdentifier("about-page")
        }
    }

    private var dataSection: some View {
        let build = AboutCopy.Build(preview: store.meta.preview, allowUnapproved: store.meta.allowUnapproved)
        return Section {
            let data = Copy.dataFooter(store.meta.dataAsOf, language)
            PhraseLines(phrases: Self.phrases(data))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: data.spokenSeparators))
                .foregroundStyle(Theme.ink)
                .frame(minHeight: Theme.minTarget, alignment: .leading)
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("about-data")
            ForEach(Language.allCases, id: \.self) { editionLanguage in
                let count = Set(store.summaries.lazy.filter { $0.language == editionLanguage }.map(\.filingID)).count
                let label = editionLanguage == .ko
                    ? language("한국어 해설이 있는 공시", "Filings with Korean explanations")
                    : language("영어 해설이 있는 공시", "Filings with English explanations")
                FactRow(label: label, value: language("전체 \(store.filings.count)건 중 \(count)건",
                                                      "\(count) of \(store.filings.count)"))
                    .accessibilityIdentifier("about-coverage-\(editionLanguage.rawValue)")
            }
            FactRow(label: AboutCopy.build(language), value: AboutCopy.buildValue(build, language))
                .accessibilityIdentifier("about-build")
            FactRow(label: AboutCopy.version(language), value: Self.version)
                .accessibilityIdentifier("about-version")
        } header: {
            SectionTitle(AboutCopy.dataHeading(language)).accessibilityAddTraits(.isHeader)
        } footer: {
            SectionNote(text: AboutCopy.buildNote(build, language)).spacedFooter()
        }
    }

    /// The data line cut after its separator, so it breaks as `자료 기준 2026년 11월 19일 ·` /
    /// `DART·SEC 공시` and never leaves `공시` alone. Joined with a space, the phrases are the
    /// line unchanged.
    nonisolated static func phrases(_ line: String) -> [String] {
        let parts = line.components(separatedBy: Titles.separator)
        guard parts.count == 2 else { return [line] }
        // Drop only the trailing space: the no-break space before the dot stays.
        return [parts[0] + Titles.separator.dropLast(), parts[1]]
    }

    /// `0.5.2 (1)`: the marketing version and the build number from the app's Info.plist.
    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

/// The four steps as a vertical line of symbols, the step text beside each.
private struct ProcessDiagram: View {
    private static let spacing: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var mark: CGFloat = 36
    let steps: [AboutCopy.Step]
    @Environment(\.language) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: step.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                        .frame(width: mark, height: mark)
                        .background(Circle().fill(Theme.tint))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(words: step.title(language))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                        HeldTailText(text: step.body(language))
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                // Each step but the last draws the line down to the next symbol's centre; that
                // symbol's filled circle covers its end.
                .background(alignment: .topLeading) {
                    if index < steps.count - 1 {
                        GeometryReader { row in
                            Rectangle()
                                .fill(Theme.line)
                                .frame(width: 2, height: row.size.height + Self.spacing)
                                .offset(x: mark / 2 - 1, y: mark / 2)
                        }
                        .accessibilityHidden(true)
                    }
                }
            }
        }
    }
}

/// Opens the About sheet from `AboutModel`; "show the welcome again" there closes the sheet,
/// then opens the welcome.
struct AboutPresentation: ViewModifier {
    @Bindable var about: AboutModel
    let guide: GuideModel
    let store: BundleStore

    func body(content: Content) -> some View {
        content
            .environment(about)
            .sheet(isPresented: $about.isPresented, onDismiss: {
                if about.takeGuideRequest() { guide.reopen() }
            }) {
                AboutView(store: store)
                    .environment(about)
                    #if os(iOS)
                    .presentationSizing(.form)
                    #else
                    .frame(width: 520, height: 680)
                    #endif
            }
    }
}

/// The muted line under a summary, then a link to the About screen (D130).
struct HowWrittenNote: View {
    @Environment(\.language) private var language
    @Environment(AboutModel.self) private var about: AboutModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeldTailText(text: PageCopy.howWritten(language))
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                // A Mac list cuts a section footer to one line unless told otherwise.
                .lineLimit(nil)
            if let about {
                Button { about.open() } label: {
                    Text(words: AboutCopy.howWrittenLink(language))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: Theme.minTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("how-written-link")
            }
        }
        .footerWithoutLine()
    }
}

/// A sentence that wraps with its last words held together (`AskCopy.keepingTail`), so no
/// line ends with one or two words alone (`답하지` / `않았어요.`). When the held words are
/// wider than the line, at the largest text sizes, it wraps as usual. VoiceOver reads the
/// plain sentence.
struct HeldTailText: View {
    let text: String

    var body: some View {
        let held = AskCopy.keepingTail(text)
        ViewThatFits(in: .horizontal) {
            // Fits when the held words fit: the wrapped text asks for no width of its own.
            ZStack(alignment: .topLeading) {
                Text(words: held.split(separator: " ").last.map(String.init) ?? held)
                    .fixedSize()
                    .hidden()
                Text(words: held)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            Text(words: text.withPlainSpaces)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text.spokenSeparators))
        .accessibilityAddTraits(.isStaticText)
    }
}
