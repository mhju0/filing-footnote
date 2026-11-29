import FootnoteKit
import SwiftUI

/// 앱 정보 / About (D119, UX-05, UX-14, UX-19): how a summary is made, the data and its
/// build, what the app does not do, the refusal reasons, and the guide again.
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
                            Text(words: AboutCopy.tagline(language))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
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
                        SectionNote(text: AboutCopy.figuresNote(language))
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
                                    Text(words: entry.plain)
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
                    // with the rest of the app's own information (D119).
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
            Text(words: Copy.dataFooter(store.meta.dataAsOf, language))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: Theme.minTarget, alignment: .leading)
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("about-data")
            FactRow(label: AboutCopy.build(language), value: AboutCopy.buildValue(build, language))
                .accessibilityIdentifier("about-build")
            FactRow(label: AboutCopy.version(language), value: Self.version)
                .accessibilityIdentifier("about-version")
        } header: {
            SectionTitle(AboutCopy.dataHeading(language)).accessibilityAddTraits(.isHeader)
        } footer: {
            SectionNote(text: AboutCopy.buildNote(build, language))
        }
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
    @ScaledMetric(relativeTo: .body) private var mark: CGFloat = 36
    let steps: [AboutCopy.Step]
    @Environment(\.language) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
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
                        Text(words: step.body(language))
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        // The line joins the first symbol's centre to the last one's; each symbol's filled
        // circle covers it.
        .background(alignment: .topLeading) {
            GeometryReader { proxy in
                Rectangle()
                    .fill(Theme.line)
                    .frame(width: 2, height: max(0, proxy.size.height - mark))
                    .offset(x: mark / 2 - 1, y: mark / 2)
            }
            .accessibilityHidden(true)
        }
    }
}

/// Opens the About sheet from `AboutModel`; "show the guide again" there closes the sheet,
/// then opens the guide.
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

/// The muted line under a summary, then a link to the About screen (D119).
struct HowWrittenNote: View {
    @Environment(\.language) private var language
    @Environment(AboutModel.self) private var about: AboutModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionNote(text: PageCopy.howWritten(language))
            if let about {
                Button { about.open() } label: {
                    Text(words: AboutCopy.howWrittenLink(language))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                        .frame(minHeight: Theme.minTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("how-written-link")
            }
        }
    }
}
