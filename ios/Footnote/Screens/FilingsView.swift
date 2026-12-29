import FootnoteKit
import SwiftUI

/// 공시 / Filings (D137, ADR 0013): every filing, reports included, newest first. A scope
/// control picks the followed companies or all of them, filter chips pick one kind of filing,
/// and the list is cut into days, each day into companies, so a name never repeats within a
/// day. It shows 40 rows, then 「더 보기」 adds 40 more. There are no charts here (D137).
struct FilingsView: View {
    @Environment(\.language) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.filingSelection) private var selection
    @Environment(FollowedCompanies.self) private var following
    @State private var chosenScope: FilingScope?
    @State private var group: FilingGroup?
    @State private var limit = FilingFeed.pageSize
    let store: BundleStore
    /// Gives the right column the filing it shows now, and whether a company page there stays.
    var updateDetail: ((_ filingID: String?, _ keepsCompanyPage: Bool) -> Void)?
    var initialFilingID: String?

    /// A readable line length on iPad and Mac.
    private static let readableWidth: CGFloat = 720

    private var scope: FilingScope {
        FilingScope.effective(chosen: chosenScope, followedCount: followedCount)
    }

    private var followedCount: Int { store.companies.filter { following.ids.contains($0.id) }.count }

    var body: some View {
        let followed = following.ids
        let pool = FilingFeed.pool(store: store, scope: scope, followed: followed)
        let feed = FilingFeed(filings: pool, dataAsOf: store.meta.dataAsOf, group: group, limit: limit)
        ScrollViewReader { proxy in
            SelectionList(selection: selection) {
                scopePicker
                if followedCount == 0 {
                    SectionNote(text: language("아직 담은 회사가 없어서 모든 회사의 공시를 보여드려요.",
                                               "You haven't added companies yet, so this shows every company."))
                        .headerRow()
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("news-no-follows")
                }
                if !feed.counts.groups.isEmpty {
                    chips(feed.counts, selected: feed.group)
                }
                if feed.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label(language("공시가 없어요", "No filings"), systemImage: "doc.text.magnifyingglass")
                                .accessibilityIdentifier("news-empty")
                        } description: {
                            Text(words: language("최근 12개월 동안 낸 공시가 없어요.", "Nothing filed in the last 12 months."))
                                .foregroundStyle(Theme.muted)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }
                ForEach(feed.days) { day in
                    Section {
                        ForEach(day.companies) { entry in
                            if let company = store.company(id: entry.companyID) {
                                CompanyHeaderRow(company: company, count: entry.filings.count)
                                ForEach(entry.filings) { filing in
                                    FilingRowLink(filingID: filing.id) {
                                        FilingRow(
                                            filing: filing, dataAsOf: feed.dataAsOf, company: company,
                                            dateStyle: .hidden,
                                            secondLine: store.firstSummaryLine(filingID: filing.id, language: language),
                                            showsCompany: false)
                                    }
                                }
                            }
                        }
                    } header: {
                        SectionTitle(day.heading.text(language))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("news-day-\(day.id)")
                    }
                }
                if feed.remaining > 0 {
                    Button {
                        limit = feed.shownCount + FilingFeed.pageSize
                    } label: {
                        Text(words: language("\(feed.nextPage)건 더 보기", "Show \(feed.nextPage) more"))
                            .frame(maxWidth: .infinity, minHeight: Theme.minTarget)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .tint(Theme.pine)
                    .buttonRow()
                    .accessibilityIdentifier("news-more")
                }
            }
            .onChange(of: scope) { reset(proxy) }
            .onChange(of: feed.group) { reset(proxy) }
            .onAppear {
                if initialFilingID == nil || selection?.wrappedValue != initialFilingID {
                    reconcileDetail(feed, keepsCompanyPage: true)
                }
            }
            .onChange(of: Contents(filings: feed.matches.map(\.id), followed: followed)) { old, new in
                guard old.filings != new.filings else { return }
                reconcileDetail(feed, keepsCompanyPage: old.followed != new.followed)
            }
        }
        .groupedScreen()
        .frame(maxWidth: Self.readableWidth)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .navigationTitle(language("공시", "Filings"))
        .languageToolbar()
        .accessibilityIdentifier("news-page")
    }

    private func reset(_ proxy: ScrollViewProxy) {
        limit = FilingFeed.pageSize
        proxy.scrollTo("news-top", anchor: .top)
    }

    /// The filings the list holds, and the followed companies: they tell a change of the list
    /// by adding or taking out a company from one by the reader's choice of scope or kind.
    private struct Contents: Equatable {
        let filings: [String]
        let followed: Set<String>
    }

    private func reconcileDetail(_ feed: FilingFeed, keepsCompanyPage: Bool) {
        guard let selection else { return }
        updateDetail?(feed.detail(chosen: selection.wrappedValue), keepsCompanyPage)
    }

    // MARK: Scope

    private var scopePicker: some View {
        Picker(language("어느 회사", "Which companies"), selection: Binding(
            get: { scope }, set: { chosenScope = $0 })
        ) {
            Text(words: language("담은 회사", "Added")).tag(FilingScope.followed)
            Text(words: language("\(store.companies.count)곳 모두", "All \(store.companies.count)"))
                .tag(FilingScope.all)
        }
        .pickerStyle(.segmented)
        #if os(iOS)
        .controlSize(.extraLarge)
        #endif
        .frame(minHeight: Theme.minTarget)
        .headerRow()
        .listRowSeparator(.hidden)
        .id("news-top")
        .accessibilityIdentifier("news-scope")
    }

    // MARK: Kind filter

    private func chips(_ counts: FilingGroupCounts, selected: FilingGroup?) -> some View {
        ScrollViewReader { scroller in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(language("전체", "All"), count: counts.all, isSelected: selected == nil, id: "all") {
                    group = nil
                }
                ForEach(counts.groups, id: \.group) { entry in
                    chip(entry.group.label(language), count: entry.count, isSelected: selected == entry.group,
                         id: entry.group.rawValue) {
                        group = entry.group
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
        .onChange(of: selected) { _, kind in
            Motion.perform(reduceMotion: reduceMotion) { scroller.scrollTo(kind?.rawValue ?? "all", anchor: .center) }
        }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(language("공시 종류", "Kind of filing"))
        .accessibilityIdentifier("news-chips")
    }

    @ViewBuilder
    private func chip(_ label: String, count: Int, isSelected: Bool, id: String,
                      action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            HStack(spacing: 6) {
                Text(words: label)
                Text(verbatim: String(count)).monospacedDigit().fontWeight(.semibold)
            }
            .frame(minHeight: Theme.minTarget - 16)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(Theme.pine)
        .accessibilityLabel(language("\(label) \(count)건", "\(label) \(count)"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("news-chip-\(id)")
        .id(id)
        if isSelected {
            // OnPine, not the system's white: on dark mode's pale Pine that measured 2.14:1
            // (iPad audit 2026-12-09); OnPine there is 0E1315 on 5CC2B2, 8.74:1.
            button.buttonStyle(.borderedProminent).foregroundStyle(Theme.onPine)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

/// The name that opens one company's group within a day, with how many filings follow it.
private struct CompanyHeaderRow: View {
    @Environment(\.language) private var language
    @Environment(\.navigate) private var navigate
    let company: Company
    let count: Int

    var body: some View {
        Button { navigate(.company(company.id)) } label: {
            HStack(spacing: 8) {
                CompanyName(company: company)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if count > 1 {
                    Text(words: language("\(count)건", "\(count)"))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                }
                Chevron()
            }
            .frame(minHeight: Theme.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.surface)
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(company.spokenName(language) + (count > 1 ? language(", \(count)건", ", \(count)") : ""))
        .accessibilityHint(language("회사 페이지를 열어요", "Opens the company page"))
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("news-company-\(company.id)")
    }
}
