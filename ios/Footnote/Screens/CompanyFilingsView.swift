import FootnoteKit
import SwiftUI

/// A company's full filing list (D106 kept under D137): the periodic reports, up to ten
/// filings by month, the notices row, every other filing and notice in the app under 이전 공시
/// (D138), then the end note and the link to every filing on DART or SEC. The company
/// page's 「N건 모두 보기」 opens it.
struct CompanyFilingsView: View {
    @Environment(\.language) private var language
    @Environment(\.filingSelection) private var selection
    let store: BundleStore
    let page: CompanyPage
    private struct NoticeList: Identifiable {
        var notice: Notice?
        var earlier = false
        var id: String { notice?.id ?? (earlier ? "earlier" : "recent") }
    }
    @State private var noticeList: NoticeList?

    init(store: BundleStore, page: CompanyPage) {
        self.store = store
        self.page = page
        _noticeList = State(initialValue: LaunchRoute.current?.opensNotices(page.company) == true ? NoticeList() : nil)
    }

    private var name: String { Titles.name(of: page.company, language: language) }

    /// A title another filing on the page shares gets its approved summary's first line
    /// under it, to tell the two apart (2026-11-26 review, issue 13; D106).
    private func secondLine(_ filing: Filing) -> String? {
        guard Titles.repeatedTitleIDs(page.filings + page.earlierFilings, language: language).contains(filing.id)
        else { return nil }
        return store.firstSummaryLine(filingID: filing.id, language: language)
    }

    var body: some View {
        ScrollViewReader { proxy in
            list.launchScroll(proxy)
        }
        .groupedScreen()
        .navigationTitle(language("\(name) 공시", "\(name) filings"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .languageToolbar()
        .accessibilityIdentifier("company-filings-page")
        .sheet(item: $noticeList) { list in
            NoticesSheet(page: page, matchingNotice: list.notice, earlier: list.earlier)
        }
    }

    private var list: some View {
        SelectionList(selection: selection) {
            if page.quarterReport != nil || !page.periodicReports.isEmpty {
                Section {
                    if let report = page.quarterReport {
                        FilingRowLink(filingID: report.filing.id) {
                            QuarterRow(report: report, company: page.company, dataAsOf: page.dataAsOf)
                        }
                    }
                    ForEach(page.periodicReports, id: \.filing.id) { report in
                        FilingRowLink(filingID: report.filing.id) {
                            PeriodicRow(report: report, company: page.company, dataAsOf: page.dataAsOf)
                        }
                    }
                } header: {
                    SectionTitle(language("정기 보고서", "Periodic reports"))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            ForEach(Array(page.months.enumerated()), id: \.element.id) { _, month in
                Section {
                    ForEach(month.filings) { filing in
                        FilingRowLink(filingID: filing.id) {
                            FilingRow(filing: filing, dataAsOf: page.dataAsOf, secondLine: secondLine(filing))
                        }
                    }
                } header: {
                    SectionTitle(monthTitle(month))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            if !page.notices.isEmpty {
                Section {
                    noticesRow(earlier: false)
                } header: {
                    SectionTitle(language("그 밖의 공시", "Other filings"))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            if !page.earlierFilings.isEmpty || !page.earlierNotices.isEmpty {
                Section {
                    ForEach(page.earlierFilings) { filing in
                        FilingRowLink(filingID: filing.id) {
                            FilingRow(filing: filing, dataAsOf: page.dataAsOf, dateStyle: .full, secondLine: secondLine(filing))
                        }
                    }
                    if !page.earlierNotices.isEmpty {
                        noticesRow(earlier: true)
                    }
                } header: {
                    SectionTitle(language("이전 공시", "Earlier filings"))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("earlier-filings")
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
                Text(words: Copy.endNote(
                    listed: page.filings.count, capped: page.isCapped, earlier: page.earlierFilings.count, language))
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func monthTitle(_ month: FilingMonth) -> String {
        Formatting.month(month.month, year: month.year, currentYear: page.dataAsOf.year, language: language)
    }

    private func noticesRow(earlier: Bool) -> some View {
        Button {
            noticeList = NoticeList(earlier: earlier)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(words: earlier
                        ? Copy.earlierNoticesRow(count: page.earlierNotices.count, language)
                        : Copy.noticesRow(count: page.notices.count, language))
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                    Text(words: Copy.noticeBreakdown(
                        earlier ? CompanyPage.counts(of: page.earlierNotices) : page.noticeCounts, language))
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
        .accessibilityIdentifier(earlier ? "earlier-notices" : "recent-notices")
    }
}
