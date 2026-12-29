import FootnoteKit
import SwiftUI

/// Browse initials or search for a term in either language.
/// Definitions open inline on iPhone and in the detail column on iPad and Mac.
struct GlossaryView: View {
    @Environment(\.language) private var language
    @Environment(\.glossarySelection) private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AboutModel.self) private var about: AboutModel?
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var typeSize
    #endif
    @State private var query = ""
    @State private var expanded: Set<String>
    let store: BundleStore
    let focus: String?

    init(store: BundleStore, focus: String? = nil) {
        self.store = store
        self.focus = focus
        _expanded = State(initialValue: Set([focus].compactMap { $0 }))
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sections: [GlossarySection] {
        store.glossarySections(language: language, matching: query)
    }

    var body: some View {
        ScrollViewReader { proxy in
            let sections = sections
            SelectionList(selection: selection) {
                DirectorySearchField(
                    title: language("용어 검색", "Search terms"),
                    prompt: language("용어 또는 약어", "Term or abbreviation"),
                    identifier: "glossary-search", query: $query)
                    .headerRow()
                if sections.isEmpty {
                    Text(words: language("검색 결과가 없어요. 더 짧은 용어로 검색해 보세요.",
                                         "No matching terms. Try a shorter search."))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .headerRow()
                        .accessibilityIdentifier("glossary-empty")
                }
                ForEach(sections) { group in
                    let section = Section {
                        ForEach(group.entries) { entry in
                            if let selection {
                                SelectableRow(
                                    value: entry.termKey, selection: selection, route: .glossary(entry.termKey),
                                    identifier: "glossary-\(entry.termKey)"
                                ) {
                                    GlossaryTermRow(entry: entry)
                                }
                            } else {
                                GlossaryEntryRow(
                                    entry: entry, isFocused: entry.termKey == focus,
                                    isExpanded: expanded.contains(entry.termKey)
                                ) {
                                    Motion.perform(reduceMotion: reduceMotion) {
                                        if expanded.remove(entry.termKey) == nil {
                                            expanded.insert(entry.termKey)
                                        }
                                    }
                                }
                                .id(entry.termKey)
                            }
                        }
                    } header: {
                        SectionTitle(title(of: group))
                            .accessibilityAddTraits(.isHeader)
                    }
                    #if os(iOS)
                    if #available(iOS 26.0, *) {
                        section.sectionIndexLabel(isSearching ? nil : indexLabel(of: group))
                    } else {
                        section
                    }
                    #else
                    section
                    #endif
                }
                // The About screen opens from the end of the glossary, where the guide row was
                // (owner pick q1 reopen A); the guide row is on that screen now (D130).
                if let about, !isSearching {
                    Section {
                        LinkRow(title: AboutCopy.openRow(language)) { about.open() }
                            .accessibilityIdentifier("about-open")
                            .id(PageScroll.end)
                    }
                }
            }
            .toolbar {
                // The jump menu is on every platform: each item is a full-size menu row, so
                // it is the 44 pt way to jump. iOS 26 also shows the native index, which is
                // dragged rather than tapped (2026-11-26 review, issue 12).
                if !isSearching, sections.count > 1 {
                    ToolbarItem {
                        Menu {
                            ForEach(sections) { group in
                                if let first = group.entries.first {
                                    Button(title(of: group)) { proxy.scrollTo(first.termKey, anchor: .top) }
                                }
                            }
                        } label: {
                            // Not the symbol `textformat.abc`: a toolbar draws it in the bundle's
                            // language, 가나다 over an English glossary.
                            Text(verbatim: language("가나다", "ABC"))
                                .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(language("초성으로 이동", "Jump to letter"))
                        .accessibilityIdentifier("glossary-index")
                    }
                }
            }
            .task(id: focus) {
                guard let focus else { return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                proxy.scrollTo(focus, anchor: .top)
            }
            .task { if focus == nil { await scrollToSelection(selection?.wrappedValue, proxy) } }
            .launchScroll(proxy)
        }
        .groupedScreen()
        .navigationTitle(language("용어", "Glossary"))
        #if os(iOS)
        // The inline title of 찾기 comes along to this page. On iPhone, between Back and two
        // buttons, it was cut to `Glossa…` at the accessibility sizes. An iPad column has room
        // for it, and a list that opens at the chosen term left a large title half under Back.
        .toolbarTitleDisplayMode(typeSize.isAccessibilitySize && selection == nil ? .large : .automatic)
        #endif
        .languageToolbar()
        .accessibilityIdentifier("glossary-page")
    }

    private func title(of group: GlossarySection) -> String {
        switch group.kind {
        case .keyTerms: language("자주 보는 용어", "Key terms")
        case .initial(let initial): initial
        }
    }

    /// The native index shows initials only; the key terms sit at the top, reachable from
    /// the jump menu.
    private func indexLabel(of group: GlossarySection) -> String? {
        if case .initial(let initial) = group.kind { return initial }
        return nil
    }
}

/// Scrolls a list to the row chosen before it appeared, after it has laid out.
@MainActor private func scrollToSelection(_ id: String?, _ proxy: ScrollViewProxy) async {
    guard let id else { return }
    try? await Task.sleep(for: .milliseconds(300))
    proxy.scrollTo(id, anchor: .center)
}

private struct GlossaryEntryRow: View {
    @Environment(\.language) private var language
    let entry: GlossaryEntry
    let isFocused: Bool
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    GlossaryTermRow(entry: entry)
                    Spacer(minLength: 4)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? language("펼쳐짐", "Expanded") : language("접힘", "Collapsed"))
            .accessibilityAddTraits(isFocused ? .isSelected : [])
            .accessibilityIdentifier("glossary-\(entry.termKey)")
            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(words: entry.plain)
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let formal = entry.formal {
                        Text(words: PageCopy.formalTerm(formal, language))
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.bottom, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("glossary-definition-\(entry.termKey)")
            }
        }
        .listRowBackground(isFocused ? Theme.tint : Theme.surface)
    }
}

private struct GlossaryTermRow: View {
    let entry: GlossaryEntry

    var body: some View {
        Text(words: entry.term)
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            .frame(minHeight: Theme.minTarget, alignment: .leading)
    }
}

/// The split view's detail column for one term.
struct GlossaryDetailView: View {
    @Environment(\.language) private var language
    let entry: GlossaryEntry

    var body: some View {
        List {
            Text(words: entry.term)
                .font(.title.bold())
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .headerRow()
                .accessibilityAddTraits(.isHeader)
            Section {
                Text(words: entry.plain)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)
                if let formal = entry.formal {
                    Text(words: PageCopy.formalTerm(formal, language))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                        .listRowBackground(Theme.surface)
                }
            }
        }
        .groupedScreen()
        .screenTitle(entry.term)
        .accessibilityIdentifier("glossary-detail")
    }
}

/// The filing and annual pages' link to the glossary entry for their category (board 20:
/// "Glossary for a tagged term"). Hidden when the bundle has no entry for it.
struct GlossaryLinkSection: View {
    @Environment(\.language) private var language
    @Environment(\.navigate) private var navigate
    let store: BundleStore
    let category: FilingCategory

    var body: some View {
        let key = Glossary.key(for: category)
        if let entry = store.glossaryEntry(termKey: key, language: language) {
            Section {
                LinkRow(title: Copy.glossaryLink(entry.term, language)) { navigate(.glossary(key)) }
                    .accessibilityIdentifier("glossary-link")
            }
        }
    }
}

/// Shown instead of the app when the bundled data file cannot be used. Plain on purpose:
/// it only happens to a broken build.
struct BundleErrorView: View {
    @Environment(\.language) private var language
    let error: BundleError

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(Theme.ink)
                .accessibilityHidden(true)
            Text(words: language("데이터 파일을 열 수 없어요", "The data file can’t be opened"))
                .font(.title2.bold())
                .foregroundStyle(Theme.ink)
            Text(words: message)
                .font(.body)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            // The system's message stays one tap away, in its own language, so the line
            // above never switches language mid-sentence (UX-16).
            if let technical {
                DisclosureGroup(language("자세히 보기", "Details")) {
                    Text(verbatim: technical)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .tint(Theme.pine)
                .accessibilityIdentifier("bundle-error-details")
            }
        }
        .padding(24)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .center)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }

    private var message: String {
        switch error {
        case .developmentBundle, .previewBundle:
            language(
                "이 빌드에는 개발용 데이터 파일이 들어 있어요. 출시용 빌드는 승인된 요약만 담은 데이터 파일이 필요해요.",
                "This build holds a development data file. A release build needs a data file with approved summaries only.")
        case .unsupportedSchemaVersion(let found, let supported):
            language(
                "데이터 파일 형식 \(found)은 이 앱이 읽는 형식 \(supported)과 달라요.",
                "The data file has format \(found); this app reads format \(supported).")
        case .cannotOpen, .sqlite:
            language("앱에 담긴 데이터 파일을 읽지 못했어요. 앱을 지우고 다시 설치해 주세요.",
                     "The app couldn’t read its data file. Delete the app and install it again.")
        case .missingBuildMeta, .invalidValue:
            language("데이터 파일의 내용이 형식에 맞지 않아요.", "The data file’s contents do not match its format.")
        }
    }

    /// The system's own message, shown under 자세히 보기 / Details.
    private var technical: String? {
        switch error {
        case .cannotOpen(_, let message), .sqlite(let message): message
        default: nil
        }
    }
}
