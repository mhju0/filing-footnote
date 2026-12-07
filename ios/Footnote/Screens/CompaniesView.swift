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
    @State private var sort: CompanySort = .latest
    @State private var query = LaunchRoute.searchQuery ?? ""
    let store: BundleStore
    var open: ((Route) -> Void)?

    var body: some View {
        List {
            if !CompanySearch(query).isActive {
                Text(words: Copy.appIntro(store.meta.dataAsOf, language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .secondaryCaption()
                    .headerRow()
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("app-intro")
            }
            CompanyDirectory(store: store, query: $query, market: $market, sort: $sort, showsDataFooter: true, open: open) { company in
                NavigationLink(value: Route.company(company.id)) {
                    CompanyRow(company: company, latest: store.latestFiling(companyID: company.id),
                               revenue: RowRevenueChange(store: store, companyID: company.id))
                }
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("company-\(company.id)")
            }
            if !CompanySearch(query).isActive {
                HelpSection(store: store)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .groupedScreen()
        .navigationTitle(language("찾기", "Find"))
        #if os(iOS)
        // A large title, as on the other tabs; the sort is an icon menu at the trailing edge,
        // beside the language button, so the title keeps the bar to itself (D124). At
        // accessibility sizes a large title beside the two buttons is clipped on a narrow
        // phone, so the bar's own inline title takes its place.
        .toolbarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .inlineLarge)
        // The inline large title leaves the list's top margin for a title it no longer
        // draws there; the intro line sits under the search field as before.
        .contentMargins(.top, 0, for: .scrollContent)
        #endif
        .companySearch($query, placement: phoneSearchPlacement)
        .toolbar {
            if !CompanySearch(query).isActive {
                #if os(iOS)
                ToolbarItem(placement: .topBarTrailing) { CompanySortMenu(sort: $sort, iconOnly: true) }
                #else
                ToolbarItem { CompanySortMenu(sort: $sort) }
                #endif
            }
        }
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
            prompt: Text(verbatim: language("기업, 공시, 용어", "Companies, filings, terms")))
    }
}

private struct CompanyDirectory<Row: View>: View {
    @Environment(\.language) private var language
    let store: BundleStore
    @Binding var query: String
    @Binding var market: Regulator
    @Binding var sort: CompanySort
    var showsDataFooter = false
    /// Set in the sidebar; see `DirectoryMatchSections`.
    var open: ((Route) -> Void)?
    @ViewBuilder let row: (Company) -> Row

    var body: some View {
        let search = CompanySearch(query)
        let companies = search.isActive
            ? search.companies(in: store, language: language)
            : sort.companies(in: market, store: store, language: language)

        // The search field is the system one (`companySearch`); sort is a toolbar menu
        // (2026-11-26 review, issue 7).
        if !search.isActive {
            CompanyMarketPicker(market: $market)
                .padding(.bottom, 8)
                .headerRow()
                .listRowSeparator(.hidden)
            if sort == .marketCap {
                MarketCapNote()
                    .headerRow()
                    .listRowSeparator(.hidden)
            }
        }

        // A search that finds filings or terms but no company leaves the company section
        // out; the empty state shows only when nothing at all matches (D124).
        let matches = search.isActive ? store.directoryMatches(query, language: language) : nil
        let findsOthers = matches.map { !$0.isEmpty } ?? false
        if !(search.isActive && companies.isEmpty && findsOthers) {
            Section {
                if search.isActive && companies.isEmpty {
                    ContentUnavailableView {
                        Label(language("찾는 결과가 없어요", "No matches"), systemImage: "magnifyingglass")
                    } description: {
                        Text(words: language("기업명이나 종목 코드에 ‘배당’ 같은 공시 유형을 붙여 보세요.",
                                              "Try a company name or ticker with a filing type, like “Samsung dividend”."))
                    }
                    .listRowBackground(Theme.surface)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("company-search-empty")
                }
                ForEach(companies, content: row)
            } header: {
                if search.isActive && !companies.isEmpty {
                    SectionTitle(language("한국·미국 전체", "Across both markets"))
                }
            } footer: {
                if showsDataFooter && !search.isActive {
                    DataFooter(meta: store.meta)
                }
            }
        }
        if let matches {
            DirectoryMatchSections(store: store, matches: matches, open: open)
            if showsDataFooter {
                Section {} footer: { DataFooter(meta: store.meta) }
            }
        }
    }
}

private struct CompanySearch {
    private let query: String

    init(_ query: String) {
        self.query = Self.normalized(query)
    }

    var isActive: Bool { !query.isEmpty }

    func companies(in store: BundleStore, language: Language) -> [Company] {
        store.companies.filter { company in
            [company.nameKo, Titles.name(of: company, language: .en), company.nameEn, company.ticker]
                .contains { Self.normalized($0).contains(query) }
        }
        .sorted { CompanySort.namePrecedes($0, $1, language: language) }
    }

    private static func normalized(_ text: String) -> String { SearchText.normalized(text) }
}

/// Below the companies a search finds: recent filings whose type or title matches, and
/// glossary terms (2026-11-26 review, issue 15). On iPhone a row pushes its screen; in the
/// sidebar `open` shows it in the split view's columns.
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
                            companyName: store.company(id: filing.companyID).map { Titles.name(of: $0, language: language) },
                            dateStyle: .full, secondLine: store.firstSummaryLine(filingID: filing.id, language: language))
                    }
                }
            } header: {
                SectionTitle(language("공시", "Filings"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                if matches.filingCount > matches.filings.count {
                    SectionNote(text: language(
                        "맞는 공시 \(matches.filingCount)건 중 최근 \(matches.filings.count)건이에요.",
                        "The latest \(matches.filings.count) of \(matches.filingCount) matching filings."))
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
                SectionTitle(language("용어", "Glossary"))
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

enum CompanySort: CaseIterable {
    case latest, name, marketCap

    func title(_ language: Language) -> String {
        switch self {
        case .latest: language("최근 공시순", "Latest filing")
        case .name: language("이름순", "Company name")
        case .marketCap: language("시가총액순", "Market cap")
        }
    }

    func companies(in market: Regulator, store: BundleStore, language: Language) -> [Company] {
        let companies = store.companies.filter { $0.regulator == market }
        // The same date the row shows under the name.
        let dates = self == .latest
            ? Dictionary(uniqueKeysWithValues: companies.compactMap { company in
                store.latestFiling(companyID: company.id).map { (company.id, $0.filedOn) }
            })
            : [:]
        return companies.sorted { lhs, rhs in
            switch self {
            case .latest:
                switch (dates[lhs.id], dates[rhs.id]) {
                case (let left?, let right?) where left != right: return left > right
                case (_?, nil): return true
                case (nil, _?): return false
                default: break
                }
            case .marketCap:
                let a = MarketCapSnapshot.position(lhs)
                let b = MarketCapSnapshot.position(rhs)
                if a != b { return a < b }
            case .name:
                break
            }
            return Self.namePrecedes(lhs, rhs, language: language)
        }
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

/// The sort as a toolbar menu (2026-11-26 review, issues 5 and 7): a native toolbar control,
/// so it reads in light and dark and in an inactive Mac window. It shows the current order
/// beside the symbol on the Mac and the symbol alone on iPhone (D124).
private struct CompanySortMenu: View {
    @Environment(\.language) private var language
    @Binding var sort: CompanySort
    /// The iPhone's Companies bar shows the symbol only (D124); the menu marks the current
    /// order, and VoiceOver reads it as the value.
    var iconOnly = false

    var body: some View {
        Menu {
            Picker(language("정렬", "Sort by"), selection: $sort) {
                ForEach(CompanySort.allCases, id: \.self) { option in
                    Text(option.title(language)).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            // An HStack, not a Label: the iOS toolbar reduces a Label to its icon, and the
            // current order should stay visible (DESIGN.md, Companies list).
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .accessibilityHidden(true)
                if !iconOnly {
                    Text(words: sort.title(language))
                }
            }
            .fixedSize()
            #if os(iOS)
            .padding(.horizontal, 6)
            .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
            .contentShape(Rectangle())
            #endif
        }
        #if os(iOS)
        .accessibilityShowsLargeContentViewer {
            Image(systemName: "arrow.up.arrow.down")
            Text(verbatim: language("정렬", "Sort by") + ": " + sort.title(language))
        }
        #endif
        .sensoryFeedback(.selection, trigger: sort)
        .accessibilityLabel(language("정렬", "Sort by"))
        .accessibilityValue(sort.title(language))
        .accessibilityIdentifier("company-sort")
    }
}

/// Dated rank order from ADR 0009. Only the order is bundled.
enum MarketCapSnapshot {
    static let date = CivilDate(iso: "2026-11-20")!
    private static let korea = ["005930", "000660", "207940", "005380", "000270", "006400", "035420", "066570", "051910"]
    private static let us = ["AAPL", "MSFT", "GOOGL", "NVDA", "AMZN", "META", "TSLA", "WMT", "COST"]

    static func position(_ company: Company) -> Int {
        (company.regulator == .dart ? korea : us).firstIndex(of: company.ticker) ?? Int.max
    }
}

private struct MarketCapNote: View {
    @Environment(\.language) private var language

    var body: some View {
        let date = Formatting.fullDate(MarketCapSnapshot.date, language: language)
        SectionNote(text: language("시가총액 순위 기준일 \(date)", "Market cap ranking as of \(date)"))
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

/// A company: its name, then its newest filing's date and type (2026-11-26 review, issue 2).
/// The name wraps only between words; a one-word name wider than the row shrinks instead
/// (issue 4).
struct CompanyRow: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(FollowedCompanies.self) private var following
    let company: Company
    let latest: LatestFiling?
    var revenue: RowRevenueChange?
    var isSelected = false

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    UnbrokenWords(text: Titles.name(of: company, language: language))
                        .font(.body)
                        .foregroundStyle(onFill ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.ink))
                    if following.ids.contains(company.id) {
                        Image(systemName: "bookmark.fill")
                            .font(.caption)
                            .foregroundStyle(onFill ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.pine))
                            .accessibilityHidden(true)
                    }
                }
                if let latest {
                    Text(words: Copy.latestFiling(latest, language))
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .secondaryCaption()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let revenue {
                RevenueChange(change: revenue, onFill: onFill)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
        #if os(iOS)
        .padding(.vertical, 6)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var onFill: Bool {
        #if os(iOS)
        isSelected
        #else
        false
        #endif
    }

    private var secondary: AnyShapeStyle {
        onFill ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.muted)
    }

    private var spoken: String {
        var parts = [Titles.name(of: company, language: language)]
        if following.ids.contains(company.id) { parts.append(language("관심 기업", "Following")) }
        if let revenue {
            parts += [revenue.metric.name(language), PageCopy.fiscalYear(revenue.fiscalYear, language),
                      Formatting.percentChangeSpoken(revenue.percent, language: language)]
        }
        if let latest { parts.append(Copy.latestFilingSpoken(latest, language)) }
        return parts.joined(separator: ", ")
    }
}

/// The newest annual revenue change a company row shows (UX-02): the same row the summary
/// card's year figure reads (`CompanyAnswerer.summary`), so the two never disagree. Nil when
/// the card shows no change: no annual report, or a change the app refuses to compute.
struct RowRevenueChange: Hashable {
    let metric: ReportedMetric
    let fiscalYear: Int
    let percent: Decimal

    init?(store: BundleStore, companyID: String) {
        guard let figures = CompanyAnswerer.summary(store: store, companyID: companyID)?.yearFigures,
              case .year(let fiscalYear) = figures.span,
              let row = figures.rows.first, row.current != nil,
              case .result(let percent)? = row.change else { return nil }
        metric = row.metric
        self.fiscalYear = fiscalYear
        self.percent = percent
    }
}

/// The trailing figure on a company row: the change with its glyph in the text colour,
/// over the metric's name (D106: glyph plus word, never colour alone; VoiceOver reads the
/// row's label, which says the direction in words).
private struct RevenueChange: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let change: RowRevenueChange
    let onFill: Bool

    var body: some View {
        VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            Text(verbatim: Formatting.percentWithGlyph(change.percent))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(onFill ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.ink))
                .lineLimit(1)
            Text(words: change.metric.name(language))
                .font(.footnote)
                .foregroundStyle(onFill ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.muted))
                .secondaryCaption()
        }
        .fixedSize()
    }
}

/// The iPad and Mac sidebar: the news and glossary, then the companies by market.
struct SidebarView: View {
    enum Item: Hashable {
        case mine, filings, find
    }

    @Environment(\.language) private var language
    @Binding var selection: Item?

    var body: some View {
        List(selection: $selection) {
            Label(language("내 회사", "My companies"), systemImage: "star")
                .tag(Item.mine)
            Label(language("공시", "Filings"), systemImage: "doc.text")
                .tag(Item.filings)
            Label(language("찾기", "Find"), systemImage: "magnifyingglass")
                .tag(Item.find)
        }
        .navigationTitle(Text(verbatim: "Footnote"))
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        #endif
    }
}

/// The end of 찾기: the glossary and About, which no longer have tabs of their own. The
/// glossary row shows only when the bundle holds glossary rows in the current language (R-24).
private struct HelpSection: View {
    @Environment(\.language) private var language
    @Environment(AboutModel.self) private var about: AboutModel?
    let store: BundleStore

    var body: some View {
        Section {
            if !store.glossary(language: language).isEmpty {
                NavigationLink(value: Route.glossary(nil)) {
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
                    .frame(minHeight: Theme.minTarget)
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
                .frame(width: 28)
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
        .accessibilityElement(children: .combine)
    }
}
