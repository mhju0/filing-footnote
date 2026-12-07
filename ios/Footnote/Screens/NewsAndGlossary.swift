import FootnoteKit
import SwiftUI

/// 공시 / Filings: the filings the company pages list, across every company, newest first and
/// grouped by day (`NewsFeed`, D86). Rows are the company page's (tag, title) with the
/// company's name in place of the date the heading already gives, and the first line of the
/// filing's approved summary under the title when it has one (D106).
struct NewsView: View {
    @Environment(\.language) private var language
    @Environment(\.filingSelection) private var selection
    @Environment(FollowedCompanies.self) private var following
    @State private var category: FilingCategory?
    @State private var managesCompanies = false
    let store: BundleStore
    var updateDetail: ((String?) -> Void)?
    var initialFilingID: String?

    private var followingOnly: Bool { following.newsFollowingOnly }

    var body: some View {
        @Bindable var preferences = following
        let unfiltered = store.newsFeed
        let scoped = followingOnly ? unfiltered.followedCompanies(following.ids) : unfiltered
        let feed = category.map { scoped.filtered(to: $0) } ?? scoped
        let needsCompanies = followingOnly && !store.companies.contains { following.ids.contains($0.id) }
        ScrollViewReader { proxy in
            SelectionList(selection: selection) {
                Text(words: newsDate)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    .id("news-top")
                if !store.companies.isEmpty {
                    Picker(language("기업 범위", "Company filter"), selection: $preferences.newsFollowingOnly) {
                        Text(language("전체 기업", "All companies")).tag(false)
                        Text(language("관심 기업", "Following")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    #if os(iOS)
                    .controlSize(.extraLarge)
                    #endif
                    .frame(minHeight: Theme.minTarget)
                    .headerRow()
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("news-scope")
                }
                if !scoped.isEmpty && (category.map { scoped.availableCategories.contains($0) } ?? true) {
                    typeFilter(scoped.availableCategories)
                        .footnoteTip(NewsFilterTip())
                }
                if feed.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label(needsCompanies ? language("관심 기업을 골라 보세요", "Choose companies to follow")
                                                 : language("최근 공시가 없어요", "No recent filings"),
                                  systemImage: needsCompanies ? "bookmark" : "doc.text.magnifyingglass")
                                .accessibilityIdentifier("news-empty")
                        } description: {
                            Text(words: needsCompanies ? language("고른 기업의 공시를 여기에 모아 봐요.",
                                                                  "Their filings will appear here.") : emptyMessage)
                        } actions: {
                            if needsCompanies {
                                Button { managesCompanies = true } label: {
                                    Text(words: language("기업 고르기", "Choose companies")).frame(minHeight: Theme.minTarget)
                                }
                                    .accessibilityIdentifier("choose-companies")
                            } else if category != nil {
                                Button { category = nil } label: {
                                    Text(words: language("모든 유형 보기", "Show all filing types")).frame(minHeight: Theme.minTarget)
                                }
                                    .accessibilityIdentifier("clear-filing-type")
                            }
                        }
                        .listRowBackground(Theme.surface)
                    }
                }
                ForEach(feed.days) { day in
                    Section {
                        ForEach(day.filings) { filing in
                            FilingRowLink(filingID: filing.id) {
                                FilingRow(
                                    filing: filing, dataAsOf: feed.dataAsOf,
                                    companyName: store.company(id: filing.companyID)
                                        .map { Titles.name(of: $0, language: language) },
                                    dateStyle: .hidden,
                                    secondLine: store.firstSummaryLine(filingID: filing.id, language: language))
                            }
                        }
                    } header: {
                        SectionTitle(dayTitle(day.date, dataAsOf: feed.dataAsOf))
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                if !feed.isEmpty {
                    Section {
                    } footer: {
                        SectionNote(text: endNote(for: feed))
                    }
                }
            }
            .task { await scrollToSelection(selection?.wrappedValue, proxy) }
            .onChange(of: category) {
                if category != nil { NewsFilterTip().invalidate(reason: .actionPerformed) }
                proxy.scrollTo("news-top", anchor: .top)
            }
            .onChange(of: followingOnly) { proxy.scrollTo("news-top", anchor: .top) }
            .onAppear {
                if initialFilingID == nil || selection?.wrappedValue != initialFilingID {
                    reconcileDetail(feed.filings.map(\.id))
                }
            }
            .onChange(of: feed.filings.map(\.id)) { _, ids in reconcileDetail(ids) }
        }
        .groupedScreen()
        .navigationTitle(language("공시", "Filings"))
        .toolbar {
            if followingOnly && !needsCompanies {
                ToolbarItem {
                    Button { managesCompanies = true } label: {
                        Label(language("관심 기업 편집", "Edit followed companies"), systemImage: "list.bullet")
                            .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                    }
                    .accessibilityIdentifier("edit-following")
                }
            }
        }
        .sheet(isPresented: $managesCompanies) { FollowedCompaniesSheet(companies: store.companies) }
        .languageToolbar()
        .accessibilityIdentifier("news-page")
    }

    private func reconcileDetail(_ visibleIDs: [String]) {
        guard let selection, !visibleIDs.contains(selection.wrappedValue ?? "") else { return }
        updateDetail?(visibleIDs.first)
    }

    /// `11월 17일`; the year is added for a day in an earlier year than the data date.
    private func dayTitle(_ date: CivilDate, dataAsOf: CivilDate) -> String {
        date.year == dataAsOf.year
            ? Formatting.monthDay(date, language: language)
            : Formatting.fullDate(date, language: language)
    }

    private var newsDate: String {
        let date = Formatting.fullDate(store.meta.dataAsOf, language: language)
        return language("\(date)까지의 수시공시", "Event filings through \(date)")
    }

    private func typeFilter(_ available: [FilingCategory]) -> some View {
        let label = language("공시 유형", "Filing type")
        let all = language("전체 공시", "All filings")
        let selected = category?.label(language) ?? all
        return Menu {
            Picker(label, selection: $category) {
                Text(words: all).tag(nil as FilingCategory?)
                ForEach(available, id: \.self) { type in
                    Text(words: type.label(language)).tag(Optional(type))
                }
            }
            .pickerStyle(.inline)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Text(words: label).foregroundStyle(Theme.ink).fixedSize()
                    Spacer()
                    filterValue(selected).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(words: label).foregroundStyle(Theme.ink)
                    filterValue(selected)
                }
            }
            .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.surface)
        .accessibilityLabel(label)
        .accessibilityValue(selected)
        .accessibilityIdentifier("news-type")
    }

    private func filterValue(_ value: String) -> some View {
        HStack(spacing: 6) {
            Text(words: value).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(Theme.pine)
    }

    private var emptyMessage: String {
        if followingOnly && category == nil {
            return language("이 자료에 담긴 관심 기업의 최근 수시공시가 없어요.",
                            "This edition has no recent event filings from your followed companies.")
        }
        guard category != nil else {
            return Copy.endNote(listed: 0, capped: false, language)
        }
        return language("이 유형의 최근 공시가 없어요.", "No recent filings of this type.")
    }

    private func endNote(for feed: NewsFeed) -> String {
        let count = feed.filings.count
        if followingOnly {
            return feed.isCapped
                ? language("관심 기업의 검색 결과 가운데 최근 \(count)건이에요.",
                           "Showing the \(count) newest matching filings from followed companies.")
                : language("관심 기업의 최근 공시 중 \(count)건이 해당해요.",
                           "Matching filings from followed companies: \(count).")
        }
        guard category != nil else {
            return Copy.newsEndNote(listed: count, capped: feed.isCapped, language)
        }
        return feed.isCapped
            ? language("이 유형의 공시 중 가장 최근 \(count)건이에요.", "Showing the \(count) newest matches.")
            : language("기업별 최근 공시 중 이 유형에 해당하는 \(count)건이에요.",
                       "Showing all \(count) matches from the companies’ recent filings.")
    }
}

/// Browse initials or search for a term in either language.
/// Definitions open inline on iPhone and in the detail column on iPad and Mac.
struct GlossaryView: View {
    @Environment(\.language) private var language
    @Environment(\.glossarySelection) private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AboutModel.self) private var about: AboutModel?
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
                            Label(language("초성으로 이동", "Jump to letter"), systemImage: "textformat.abc")
                                .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                                .contentShape(Rectangle())
                        }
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
