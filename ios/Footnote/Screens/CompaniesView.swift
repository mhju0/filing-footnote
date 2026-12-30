import FootnoteKit
import SwiftUI

/// 찾기 / Find (ADR 0013): the company directory with search, and the help rows (the
/// glossary and About) at its end. On iPad and Mac `open` shows a search result in the
/// split view's columns.
struct FindView: View {
    @Environment(\.language) private var language
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif
    @State private var market: Regulator = .dart
    @State private var query = LaunchRoute.searchQuery ?? ""
    let store: BundleStore
    var open: ((Route) -> Void)?

    var body: some View {
        List {
            CompanyDirectory(store: store, query: $query, market: $market, open: open) { company in
                PageLink(route: .company(company.id)) {
                    CompanyRow(company: company)
                }
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("company-\(company.id)")
            }
            if !CompanySearch(query).isActive {
                HelpSection(store: store)
            }
            Section {} footer: { DataFooter(meta: store.meta) }
        }
        .scrollDismissesKeyboard(.interactively)
        .groupedScreen()
        .navigationTitle(language("찾기", "Find"))
        #if os(iOS)
        // A large title, as on the other tabs. At accessibility sizes a large title beside the
        // language button is clipped on a narrow phone, so the bar's own inline title takes
        // its place.
        .toolbarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .inlineLarge)
        // The inline large title leaves the list's top margin for a title it no longer
        // draws there.
        .contentMargins(.top, 0, for: .scrollContent)
        #endif
        .companySearch($query, placement: phoneSearchPlacement)
        .languageToolbar()
    }

    private var phoneSearchPlacement: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }
}

extension View {
    /// The system search field for companies (owner pick 2026-11-26, design direction 4 B):
    /// Cancel, keyboard return and the Mac find shortcut come from the system. The prompt is
    /// the app's own copy, so it follows the in-app language, not the device's.
    fileprivate func companySearch(_ query: Binding<String>, placement: SearchFieldPlacement) -> some View {
        modifier(CompanySearchField(query: query, placement: placement))
    }
}

private struct CompanySearchField: ViewModifier {
    @Environment(\.language) private var language
    @Binding var query: String
    let placement: SearchFieldPlacement

    func body(content: Content) -> some View {
        content.searchable(
            text: $query, placement: placement,
            prompt: Text(verbatim: language("회사 이름, 종목코드, 용어", "Company, ticker or word")))
    }
}

private struct CompanyDirectory<Row: View>: View {
    @Environment(\.language) private var language
    let store: BundleStore
    @Binding var query: String
    @Binding var market: Regulator
    /// Set in the split view; see `DirectoryMatchSections`.
    var open: ((Route) -> Void)?
    @ViewBuilder let row: (Company) -> Row

    private func marketHeading(count: Int) -> String {
        switch market {
        case .dart: language("한국 회사 \(count)곳", "Korean companies (\(count))")
        case .sec: language("미국 회사 \(count)곳", "US companies (\(count))")
        }
    }

    var body: some View {
        let search = CompanySearch(query)
        let companies = search.isActive
            ? search.companies(in: store, language: language)
            : CompanyOrder.companies(in: market, store: store, language: language)

        // The search field is the system one (`companySearch`); the directory is by name.
        if !search.isActive {
            CompanyMarketPicker(market: $market)
                .padding(.bottom, 8)
                .headerRow()
                .listRowSeparator(.hidden)
        }

        // A search that finds filings or terms but no company leaves the company section
        // out; the empty state shows only when nothing at all matches (D124).
        let matches = search.isActive ? store.directoryMatches(query, language: language) : nil
        let findsOthers = matches.map { !$0.isEmpty } ?? false
        if !(search.isActive && companies.isEmpty && findsOthers) {
            Section {
                if search.isActive && companies.isEmpty {
                    ContentUnavailableView {
                        Label(language("‘\(search.text)’에 맞는 결과가 없어요", "Nothing matches ‘\(search.text)’"),
                              systemImage: "magnifyingglass")
                    } description: {
                        Text(words: language("회사 이름이나 종목코드로 찾아보세요. 예: 삼성전자, AAPL",
                                              "Try a company name or ticker, like Samsung or AAPL."))
                            .foregroundStyle(Theme.muted)
                    }
                    .listRowBackground(Theme.surface)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("company-search-empty")
                }
                ForEach(companies, content: row)
            } header: {
                if search.isActive && !companies.isEmpty {
                    SectionTitle(language("회사", "Companies"))
                        .accessibilityAddTraits(.isHeader)
                } else if !search.isActive {
                    SectionTitle(marketHeading(count: companies.count))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("company-market-heading")
                }
            }
        }
        if let matches {
            DirectoryMatchSections(store: store, matches: matches, open: open)
        }
    }
}

private struct CompanySearch {
    private let query: String
    /// What the reader typed, trimmed, for the empty-result line.
    let text: String

    init(_ query: String) {
        self.query = Self.normalized(query)
        text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isActive: Bool { !query.isEmpty }

    func companies(in store: BundleStore, language: Language) -> [Company] {
        store.companies.filter { company in
            [company.nameKo, Titles.name(of: company, language: .en), company.nameEn, company.ticker]
                .contains { Self.normalized($0).contains(query) }
        }
        .sorted { CompanyOrder.namePrecedes($0, $1, language: language) }
    }

    private static func normalized(_ text: String) -> String { SearchText.normalized(text) }
}

/// Below the companies a search finds: recent filings whose type or title matches, and
/// glossary terms (2026-11-26 review, issue 15). On iPhone a row pushes its screen; in the
/// split view `open` shows it in the columns.
private struct DirectoryMatchSections: View {
    @Environment(\.language) private var language
    let store: BundleStore
    let matches: DirectoryMatches
    let open: ((Route) -> Void)?
    @State private var selectedNotice: Notice?

    var body: some View {
        if !matches.filings.isEmpty {
            Section {
                ForEach(matches.filings) { filing in
                    row(.filing(filing.id), identifier: "search-filing-\(filing.id)") {
                        FilingRow(
                            filing: filing, dataAsOf: store.meta.dataAsOf,
                            company: store.company(id: filing.companyID),
                            dateStyle: .full, secondLine: store.firstSummaryLine(filingID: filing.id, language: language))
                    }
                }
            } header: {
                SectionTitle(language("공시", "Filings"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                if matches.filingCount > matches.filings.count {
                    SectionNote(text: language(
                        "\(matches.filingCount)건 중 최근 \(matches.filings.count)건이에요. 회사 이름을 함께 넣으면 더 좁혀져요.",
                        "The latest \(matches.filings.count) of \(matches.filingCount). Add a company name to narrow it down."))
                        .spacedFooter()
                }
            }
        }
        if let notice = matches.notice, let company = store.company(id: notice.companyID) {
            Section {
                Button { selectedNotice = notice } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(words: Titles.title(for: notice, language: language))
                            .font(.body.weight(.semibold))
                        Text(words: Titles.name(of: company, language: language) + Copy.dot
                             + Formatting.fullDate(notice.filedOn, language: language))
                            .font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("search-notice-\(notice.id)")
            } header: {
                SectionTitle(language("안내 공시", "Notices"))
            }
            .sheet(item: $selectedNotice) { chosen in
                if let page = CompanyPage(store: store, companyID: chosen.companyID) {
                    NoticesSheet(page: page, matchingNotice: chosen)
                }
            }
        }
        if !matches.terms.isEmpty {
            Section {
                ForEach(matches.terms, id: \.termKey) { entry in
                    row(.glossary(entry.termKey), identifier: "search-term-\(entry.termKey)") {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(words: entry.term)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(words: entry.plain)
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                }
            } header: {
                SectionTitle(language("용어", "Words"))
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    @ViewBuilder private func row<Label: View>(
        _ route: Route, identifier: String, @ViewBuilder label: () -> Label
    ) -> some View {
        if let open {
            Button {
                open(route)
            } label: {
                HStack(spacing: 12) {
                    label().frame(maxWidth: .infinity, alignment: .leading)
                    Chevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(Theme.surface)
            .accessibilityIdentifier(identifier)
        } else {
            NavigationLink(value: route) { label() }
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct DirectorySearchField: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focused: Bool
    let title: String
    let prompt: String
    let identifier: String
    @Binding var query: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(words: title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
                // Vertical, so a long query wraps at large text sizes rather than clips
                // (D106, accessibility audit). The field's own prompt stays on one line and
                // clips, so the prompt is drawn behind the field, where it wraps and sets the
                // height; a tap on it focuses the field. VoiceOver reads it as the hint.
                // Return ends the search, as on a one-line field.
                ZStack(alignment: .topLeading) {
                    if query.isEmpty {
                        Text(words: prompt)
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                    TextField(title, text: $query, prompt: Text(verbatim: ""), axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Theme.ink)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .focused($focused)
                        .submitLabel(.search)
                        .onSubmit { focused = false }
                        .onChange(of: query) { _, text in
                            guard text.contains(where: \.isNewline) else { return }
                            query = text.filter { !$0.isNewline }
                            focused = false
                        }
                        // A vertical field with an empty prompt has no name of its own.
                        .accessibilityLabel(title)
                        .accessibilityHint(prompt)
                        .accessibilityIdentifier(identifier)
                        // iOS keeps a growing field's height when the text gets smaller while
                        // the page is open, so each text size gets a field of its own.
                        .id(typeSize)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
                if !query.isEmpty {
                    Button {
                        query = ""
                        focused = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.muted)
                            .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(language("검색어 지우기", "Clear search"))
                    .accessibilityIdentifier("\(identifier)-clear")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, query.isEmpty ? 12 : 0)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(focused ? Theme.pine : Theme.line, lineWidth: focused ? 2 : 1)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// The directory order (D137): by name within a market, in the current language.
enum CompanyOrder {
    static func companies(in market: Regulator, store: BundleStore, language: Language) -> [Company] {
        store.companies.filter { $0.regulator == market }
            .sorted { namePrecedes($0, $1, language: language) }
    }

    static func namePrecedes(_ lhs: Company, _ rhs: Company, language: Language) -> Bool {
        let a = Titles.name(of: lhs, language: language)
        let b = Titles.name(of: rhs, language: language)
        return switch a.compare(b, options: [.caseInsensitive], locale: language.locale) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: lhs.id < rhs.id
        }
    }
}

private struct CompanyMarketPicker: View {
    @Environment(\.language) private var language
    @Binding var market: Regulator

    var body: some View {
        Picker(language("시장", "Market"), selection: $market) {
            Text(language("한국", "Korea")).tag(Regulator.dart)
            Text(language("미국", "US")).tag(Regulator.sec)
        }
        .pickerStyle(.segmented)
        #if os(iOS)
        // Segments at least 44 points tall (accessibility audit, 2026-11-26).
        .controlSize(.extraLarge)
        #endif
        .frame(minHeight: Theme.minTarget)
        .sensoryFeedback(.selection, trigger: market)
        .accessibilityIdentifier("company-market")
    }
}

/// The data date and, for a preview bundle, a second line saying summaries are left out.
struct DataFooter: View {
    @Environment(\.language) private var language
    let meta: BuildMeta

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words: Copy.dataFooter(meta.dataAsOf, language))
                .accessibilityIdentifier("data-footer")
            if meta.preview {
                Text(words: Copy.previewNote(language))
                    .accessibilityIdentifier("preview-note")
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
        .secondaryCaption()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A company in the directory (D137): its name and origin, then its ticker, and a
/// 「내 회사」 tag when it is followed. The name wraps only between words.
struct CompanyRow: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(FollowedCompanies.self) private var following
    let company: Company

    var body: some View {
        let isFollowed = following.ids.contains(company.id)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                CompanyName(company: company)
                Text(verbatim: company.ticker)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isFollowed {
                Text(words: language("내 회사", "Following"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.pine)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
        #if os(iOS)
        .padding(.vertical, 6)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(isFollowed))
    }

    private func spoken(_ isFollowed: Bool) -> String {
        var parts = [Titles.name(of: company, language: language), company.ticker, company.origin(language)]
        if isFollowed { parts.append(language("내 회사", "Following")) }
        return parts.joined(separator: ", ")
    }
}

/// The iPad and Mac sidebar: 내 회사, 공시 and 찾기.
struct SidebarView: View {
    enum Item: Hashable {
        case mine, filings, find
    }

    @Environment(\.language) private var language
    @Binding var selection: Item?

    var body: some View {
        List(selection: $selection) {
            SidebarRow(title: language("내 회사", "My companies"), symbol: "star")
                .tag(Item.mine)
            SidebarRow(title: language("공시", "Filings"), symbol: "doc.text")
                .tag(Item.filings)
            SidebarRow(title: language("찾기", "Find"), symbol: "magnifyingglass")
                .tag(Item.find)
        }
        .navigationTitle(Text(verbatim: "Footnote"))
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        #endif
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String

    var body: some View {
        #if os(iOS)
        if #available(iOS 27.0, *) {
            Label {
                Text(title).foregroundStyle(OnSelection(plain: .primary))
            } icon: {
                Image(systemName: symbol).foregroundStyle(OnSelection(plain: .tint))
            }
        } else {
            systemRow
        }
        #else
        systemRow
        #endif
    }

    /// The text colour goes with the system's own fill: grey with Pine text on iPadOS 26, the
    /// accent colour from the settings on the Mac.
    private var systemRow: some View {
        Label(title, systemImage: symbol)
    }
}

#if os(iOS)
/// iPadOS 27 fills the chosen row with Pine, and the system's white on it measured 2.14:1 in
/// dark mode, so it is OnPine there. Without focus the fill is grey and the `plain` style stays.
/// A style and not `@Environment` in the row: read there, the prominence is the list's own and
/// not the chosen row's.
private struct OnSelection<Plain: ShapeStyle>: ShapeStyle {
    let plain: Plain

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        environment.backgroundProminence == .increased ? AnyShapeStyle(Theme.onPine) : AnyShapeStyle(plain)
    }
}
#endif

/// The end of 찾기: the glossary and About, which no longer have tabs of their own. The
/// glossary row shows only when the bundle holds glossary rows in the current language (R-24).
private struct HelpSection: View {
    @Environment(\.language) private var language
    @Environment(AboutModel.self) private var about: AboutModel?
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 20
    let store: BundleStore

    var body: some View {
        Section {
            if !store.glossary(language: language).isEmpty {
                PageLink(route: .glossary(nil)) {
                    row("book", language("용어 사전", "Words explained"),
                        language("매출, 영업이익 같은 말을 쉽게 풀었어요", "Revenue, operating income and more, in plain words"))
                }
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("find-glossary")
            }
            if let about {
                Button { about.open() } label: {
                    HStack(spacing: 12) {
                        row("info.circle", language("앱 정보", "About"),
                            language("언어, 만드는 방법, 기준일", "Language, how it's made, how current"))
                        Chevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("about-open")
            }
        } header: {
            SectionTitle(language("도움말", "Help")).accessibilityAddTraits(.isHeader)
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.pine)
                .frame(width: max(28, symbolWidth))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(words: title)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                Text(words: detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: Theme.minTarget)
        .accessibilityElement(children: .combine)
    }
}
