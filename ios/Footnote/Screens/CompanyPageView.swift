import FootnoteKit
import SwiftUI
import TipKit

/// The company page (D137): the title, the follow toggle, the latest results, the latest
/// five filings with a link to the full list (`CompanyFilingsView`), then the questions.
struct CompanyPageView: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var typeSize
    let store: BundleStore
    let page: CompanyPage
    @Environment(\.filingSelection) private var selection
    @Environment(FollowedCompanies.self) private var following
    @Environment(\.drawsTitleInList) private var drawsTitleInList
    /// t2 on the summary card's year figure, then t3 on the questions once t2 has ended
    /// (D104, D107).
    @State private var tips = TipGroup(.ordered) {
        FigureSourceTip()
        AskTip()
    }

    private var name: String { Titles.name(of: page.company, language: language) }

    private var summary: CompanySummary? { CompanyAnswerer.summary(store: store, companyID: page.company.id) }

    /// t2 on a report row, for a company whose summary card has no year figure to tap: t3
    /// waits for t2, so t2 needs a control on every page that has one.
    private func reportTip(_ summary: CompanySummary?) -> FigureSourceTip? {
        if let summary, CompanySummaryCard.linksYear(summary, companyID: page.company.id) { return nil }
        return tips.currentTip as? FigureSourceTip
    }

    var body: some View {
        ScrollViewReader { proxy in
            list(proxy).launchScroll(proxy)
        }
        .groupedScreen()
        #if os(iOS)
        .navigationTitle(typeSize.isAccessibilitySize ? "" : name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(drawsTitleInList ? .hidden : .automatic, for: .navigationBar)
        #else
        .navigationTitle(name)
        .navigationSubtitle(Copy.companySubtitle(page.company, dataAsOf: page.dataAsOf, language))
        #endif
        .languageToolbar()
        .accessibilityIdentifier("company-page")
        .countsTipEvent(FootnoteTips.companyPageOpened)
    }

    private func list(_ proxy: ScrollViewProxy) -> some View {
        let summary = summary
        return SelectionList(selection: selection) {
            header
            if !drawsTitleInList { followRow }
            if let summary {
                CompanySummaryCard(
                    summary: summary, companyID: page.company.id, tip: tips.currentTip as? FigureSourceTip)
            }
            recentFilings(summary)
            AskSection(companyID: page.company.id, tip: tips.currentTip as? AskTip)
                .id(PageScroll.ask)
        }
    }

    // MARK: Follow

    /// The capsule that adds the company to 내 회사 or takes it out. It reads the same
    /// `FollowedCompanies` as 내 회사, so the two never disagree.
    private var followRow: some View {
        let isFollowing = following.ids.contains(page.company.id)
        return Button { following.toggle(page.company.id) } label: {
            HStack(spacing: 6) {
                Image(systemName: isFollowing ? "star.fill" : "star").accessibilityHidden(true)
                Text(words: isFollowing ? language("담음", "Added") : language("담기", "Add"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.semibold))
            .frame(minWidth: 72, minHeight: Theme.minTarget - 16)
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(Theme.pine)
        .modifier(FollowStyle(isOn: isFollowing))
        .sensoryFeedback(.selection, trigger: isFollowing)
        .accessibilityLabel(language("내 회사에 담기", "Add to My companies"))
        .accessibilityValue(isFollowing ? language("담음", "Added") : language("담지 않음", "Not added"))
        .accessibilityAddTraits(.isToggle)
        .accessibilityHint(isFollowing ? language("누르면 내 회사에서 빼요", "Removes it from My companies")
                                       : language("누르면 내 회사에 담아요", "Adds it to My companies"))
        .accessibilityIdentifier("company-follow")
        .frame(maxWidth: .infinity, alignment: .leading)
        .headerRow()
        .listRowSeparator(.hidden)
    }

    private struct FollowStyle: ViewModifier {
        let isOn: Bool
        @ViewBuilder func body(content: Content) -> some View {
            if isOn { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
        }
    }

    // MARK: Recent filings

    /// The newest five filings of every kind, then the link to the full list.
    @ViewBuilder private func recentFilings(_ summary: CompanySummary?) -> some View {
        let newest = FilingFeed.pool(store: store, scope: .followed, followed: [page.company.id]).prefix(Self.recentCount)
        let reportTipID = newest.first { $0.kind != .event }?.id
        Section {
            if newest.isEmpty {
                Text(words: language("최근 12개월 동안 낸 공시가 없어요.", "No filings in the last 12 months."))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
                    .listRowBackground(Theme.surface)
                    .accessibilityIdentifier("company-no-filings")
            }
            ForEach(newest) { filing in
                FilingRowLink(filingID: filing.id) {
                    FilingRow(
                        filing: filing, dataAsOf: page.dataAsOf, dateStyle: .full,
                        secondLine: store.firstSummaryLine(filingID: filing.id, language: language), showsCompany: false)
                        .footnoteTip(filing.id == reportTipID ? reportTip(summary) : nil)
                }
            }
            if listedCount > 0 || !page.notices.isEmpty {
                NavigationLink(value: Route.companyFilings(page.company.id)) {
                    Text(words: language("\(listedCount)건 모두 보기", "All \(listedCount)"))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.pine)
                        .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
                }
                .listRowBackground(Theme.surface)
                .accessibilityIdentifier("browse-filings")
            }
        } header: {
            SectionTitle(language("최근 공시", "Recent filings"))
                .accessibilityAddTraits(.isHeader)
                .id(PageScroll.filings)
        }
    }

    private static let recentCount = 5

    /// The rows the full list shows: the reports, then the event filings of the last 12 months.
    private var listedCount: Int {
        (page.quarterReport == nil ? 0 : 1) + page.periodicReports.count + page.filings.count
    }

    /// The title (name, origin tag, Pine underline) and under it the ticker and data date.
    /// The Mac shows the title in the window and the ticker as its subtitle instead.
    @ViewBuilder private var header: some View {
        #if os(iOS)
        CompanyName(company: page.company, size: .large)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("company-heading")
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            .listRowSeparator(.hidden)
        Text(words: Copy.companySubtitle(page.company, dataAsOf: page.dataAsOf, language))
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .secondaryCaption()
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        #endif
    }
}

/// Board 18: a medium-detent sheet listing each notice's date, title and original link.
struct NoticesSheet: View {
    @Environment(\.language) private var language
    @Environment(\.dismiss) private var dismiss
    let page: CompanyPage
    var matchingNotice: Notice?

    private var intro: String {
        if let matchingNotice {
            let receipt = matchingNotice.id.split(separator: ":").last.map(String.init) ?? matchingNotice.id
            return Titles.name(of: page.company, language: language) + Copy.dot + receipt
        }
        return Copy.noticesIntro(count: page.notices.count, since: page.noticesSince, dataAsOf: page.dataAsOf, language)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(matchingNotice.map { [$0] } ?? page.notices) { notice in
                        NoticeRow(notice: notice, regulator: page.company.regulator)
                    }
                } header: {
                    SectionTitle(intro)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .textCase(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 4)
                }
            }
            .groupedScreen()
            .navigationTitle(language("안내 공시", "Notices"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language("닫기", "Close")) { dismiss() }
                        .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                }
            }
        }
        .opensLinksInApp()
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 480, idealHeight: 600)
        #endif
    }
}

struct NoticeRow: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.language) private var language
    let notice: Notice
    let regulator: Regulator

    var body: some View {
        Button {
            if let url = URL(string: notice.sourceURL) { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(words: Titles.title(for: notice, language: language))
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Text(words: Formatting.monthDay(notice.filedOn, language: language))
                            .monospacedDigit()
                        if notice.isCorrected {
                            Text(words: "· " + language("정정됨", "Corrected"))
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(Theme.pine)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .frame(minHeight: Theme.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Titles.title(for: notice, language: language) + ", "
                + Formatting.fullDate(notice.filedOn, language: language))
        .accessibilityAddTraits(.isLink)
        .accessibilityHint(Copy.openOriginal(regulator, language))
    }
}
