import FootnoteKit
import SwiftUI
import TipKit

/// Board 14: the summary card and the questions to ask under it (D106), the periodic
/// reports, up to ten filings by month, the notices row, then the end note and the link to
/// every filing on DART or SEC.
struct CompanyPageView: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var typeSize
    let store: BundleStore
    let page: CompanyPage
    @Environment(\.filingSelection) private var selection
    @Environment(\.navigate) private var navigate
    @Environment(FollowedCompanies.self) private var following
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @AccessibilityFocusState(for: .voiceOver) private var focusedFiling: String?
    @State private var requestedFocus: String?
    @Environment(\.drawsTitleInList) private var drawsTitleInList
    private struct NoticeList: Identifiable {
        var notice: Notice?
        var id: String { notice?.id ?? "recent" }
    }
    @State private var noticeList: NoticeList?
    /// t2 on the summary card's year figure, then t3 on the questions once t2 has ended
    /// (D104, D107).
    @State private var tips = TipGroup(.ordered) {
        FigureSourceTip()
        AskTip()
    }

    init(store: BundleStore, page: CompanyPage) {
        self.store = store
        self.page = page
        _noticeList = State(initialValue: LaunchRoute.current?.opensNotices(page.company) == true ? NoticeList() : nil)
    }

    private var name: String { Titles.name(of: page.company, language: language) }

    private var summary: CompanySummary? { CompanyAnswerer.summary(store: store, companyID: page.company.id) }

    /// t2 on a report row, for a company whose summary card has no year figure to tap: t3
    /// waits for t2, so t2 needs a control on every page that has one.
    private func reportTip(_ summary: CompanySummary?) -> FigureSourceTip? {
        if let summary, CompanySummaryCard.linksYear(summary, companyID: page.company.id) { return nil }
        return tips.currentTip as? FigureSourceTip
    }

    /// A title another filing on the page shares gets its approved summary's first line
    /// under it, to tell the two apart (2026-11-26 review, issue 13; D106).
    private func secondLine(_ filing: Filing) -> String? {
        guard Titles.repeatedTitleIDs(page.filings, language: language).contains(filing.id) else { return nil }
        return store.firstSummaryLine(filingID: filing.id, language: language)
    }

    var body: some View {
        ScrollViewReader { proxy in
            list(proxy).launchScroll(proxy)
        }
        .groupedScreen()
        #if os(iOS)
        .navigationTitle(typeSize.isAccessibilitySize ? "" : name)
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
        .toolbar(drawsTitleInList ? .hidden : .automatic, for: .navigationBar)
        #else
        .navigationTitle(name)
        .navigationSubtitle(Copy.companySubtitle(page.company, dataAsOf: page.dataAsOf, language))
        #endif
        .languageToolbar()
        .accessibilityIdentifier("company-page")
        .countsTipEvent(FootnoteTips.companyPageOpened)
        .sheet(item: $noticeList) { list in
            NoticesSheet(page: page, matchingNotice: list.notice)
        }
    }

    private func list(_ proxy: ScrollViewProxy) -> some View {
        let summary = summary
        return SelectionList(selection: selection) {
            header
            if !drawsTitleInList { readerActions(proxy) }
            if let summary {
                CompanySummaryCard(
                    summary: summary, companyID: page.company.id, tip: tips.currentTip as? FigureSourceTip)
            }
            // D106: directly under the summary card, above the reports and filings.
            AskSection(companyID: page.company.id, tip: tips.currentTip as? AskTip)
                .id(PageScroll.ask)
            if page.quarterReport != nil || !page.periodicReports.isEmpty {
                Section {
                    if let report = page.quarterReport {
                        // The tip goes on the label: a wrapper outside the row would hide
                        // its selection tag on the Mac and shrink its button on iPad.
                        filingLink(report.filing.id) {
                            QuarterRow(report: report, company: page.company, dataAsOf: page.dataAsOf)
                                .footnoteTip(reportTip(summary))
                        }
                    }
                    ForEach(page.periodicReports, id: \.filing.id) { report in
                        filingLink(report.filing.id) {
                            PeriodicRow(report: report, company: page.company, dataAsOf: page.dataAsOf)
                                .footnoteTip(
                                    page.quarterReport == nil && report.filing.id == page.periodicReports.first?.filing.id
                                        ? reportTip(summary) : nil)
                        }
                    }
                } header: {
                    SectionTitle(language("정기 보고서", "Periodic reports"))
                }
            }
            ForEach(Array(page.months.enumerated()), id: \.element.id) { index, month in
                Section {
                    ForEach(month.filings) { filing in
                        filingLink(filing.id) {
                            FilingRow(filing: filing, dataAsOf: page.dataAsOf, secondLine: secondLine(filing))
                        }
                    }
                } header: {
                    SectionTitle(monthTitle(month, first: index == 0))
                }
            }
            if !page.notices.isEmpty {
                Section {
                    noticesRow
                } header: {
                    SectionTitle(language("그 밖의 공시", "Other filings"))
                }
            }
            Section {
                ExternalLinkRow(
                    title: Copy.allFilingsLink(page.company.regulator, language),
                    url: page.allFilingsURL)
                    .listRowBackground(Theme.surface)
            } header: {
                EmptyView()
            } footer: {
                Text(words: Copy.endNote(listed: page.filings.count, capped: page.isCapped, language))
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func filingLink<Label: View>(_ id: String, @ViewBuilder label: () -> Label) -> some View {
        FilingRowLink(filingID: id, label: label)
            .accessibilityFocused($focusedFiling, equals: id)
            .task(id: requestedFocus) {
                guard requestedFocus == id else { return }
                focusedFiling = id
                requestedFocus = nil
            }
            #if os(macOS)
            .tag(id)
            #endif
    }

    private func readerActions(_ proxy: ScrollViewProxy) -> some View {
        FlowLayout(spacing: 16, lineSpacing: 2) {
            actionButtons
            if let first = page.quarterReport?.filing.id ?? page.periodicReports.first?.filing.id ?? page.months.first?.filings.first?.id {
                Button {
                    proxy.scrollTo(first, anchor: .top)
                    if voiceOverEnabled { requestedFocus = first }
                } label: {
                    actionLabel(language("공시 목록", "Browse filings"), symbol: "list.bullet")
                }
                .accessibilityIdentifier("browse-filings")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.plain)
        .headerRow()
        .listRowSeparator(.hidden)
    }

    @ViewBuilder private var actionButtons: some View {
        let isFollowing = following.ids.contains(page.company.id)
        if let latest = store.latestFiling(companyID: page.company.id) {
            switch latest.kind {
            case .filing:
                Button {
                    if let selection { selection.wrappedValue = latest.id } else { navigate(.filing(latest.id)) }
                } label: {
                    actionLabel(language("최신 공시", "Latest filing"), symbol: "doc.text")
                }
                .accessibilityHint(Copy.latestFilingSpoken(latest, language))
                .accessibilityIdentifier("company-latest")
            case .notice:
                if let notice = store.notices.first(where: { $0.id == latest.id }) {
                    Button { noticeList = NoticeList(notice: notice) } label: {
                        actionLabel(language("최근 안내 공시", "Latest notice"), symbol: "doc.text")
                    }
                    .accessibilityHint(Copy.latestFilingSpoken(latest, language))
                    .accessibilityIdentifier("company-latest")
                }
            }
        }
        Button { following.toggle(page.company.id) } label: {
            actionLabel(isFollowing ? language("관심 기업", "Following") : language("관심 기업 추가", "Follow"),
                        symbol: isFollowing ? "bookmark.fill" : "bookmark")
        }
        .accessibilityLabel(isFollowing ? language("관심 기업에서 빼기", "Unfollow company")
                                        : language("관심 기업에 추가", "Follow company"))
        .accessibilityValue(name)
        .accessibilityIdentifier("company-follow")
    }

    private func actionLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(words: title).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.pine)
        .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
        .contentShape(Rectangle())
    }

    /// The ticker and data date under the large title. The Mac shows it as the toolbar's
    /// subtitle instead. In the guide's preview the title is drawn here too, above it.
    @ViewBuilder private var header: some View {
        #if os(iOS)
        if drawsTitleInList || typeSize.isAccessibilitySize {
            FlowLayout(spacing: 8, lineSpacing: 0) {
                ForEach(Array(name.split(separator: " ").enumerated()), id: \.offset) { _, word in
                    Text(verbatim: String(word))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
                .font(.largeTitle.bold())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: name))
                .accessibilityAddTraits([.isHeader, .isStaticText])
                .foregroundStyle(Theme.ink)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                .listRowSeparator(.hidden)
        }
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

    private func monthTitle(_ month: FilingMonth, first: Bool) -> String {
        let title = Formatting.month(
            month.month, year: month.year, currentYear: page.dataAsOf.year, language: language)
        return first ? language("최근 공시", "Recent filings") + Copy.dot + title : title
    }

    private var noticesRow: some View {
        Button {
            noticeList = NoticeList()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(words: Copy.noticesRow(count: page.notices.count, language))
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                    Text(words: Copy.noticeBreakdown(page.noticeCounts, language))
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Chevron()
            }
            .padding(.vertical, 4)
            .frame(minHeight: Theme.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .combine)
        .accessibilityHint(language("날짜와 원문 목록을 열어요", "Opens the list of dates and originals"))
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
