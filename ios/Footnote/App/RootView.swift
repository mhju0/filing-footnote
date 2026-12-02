import FootnoteKit
import SwiftUI

struct RootView: View {
    let library: Library
    let guide: GuideModel
    let about: AboutModel
    @AppStorage("language") private var stored = Language.ko.rawValue

    private var language: Language { Language(rawValue: stored) ?? .ko }

    var body: some View {
        Group {
            switch library {
            case .ready(let store, let labels):
                AppShell(store: store, labels: labels)
                    .modifier(AboutPresentation(about: about, guide: guide, store: store))
                    .modifier(GuidePresentation(guide: guide, store: store))
            case .failed(let error):
                BundleErrorView(error: error)
            }
        }
        .environment(\.language, language)
        .environment(\.locale, language.locale)
        .environment(\.questionRouter, QuestionRouting.router)
        .tint(Theme.pine)
        .opensLinksInApp()
    }
}

/// Tabs on iPhone; sidebar, content and detail columns on iPad and Mac (ADR 0008).
struct AppShell: View {
    let store: BundleStore
    let labels: FactLabels
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        #if os(iOS)
        if sizeClass == .compact {
            PhoneTabs(store: store, labels: labels)
        } else {
            // Measured above the split view, so its first frame already has the portrait style.
            GeometryReader { window in
                if window.size.width > 0 && window.size.height > 0 {
                    SplitShell(store: store, labels: labels, isPortrait: window.size.height > window.size.width)
                }
            }
        }
        #else
        SplitShell(store: store, labels: labels)
        #endif
    }
}

/// Resolves a route to its screen; shared by every navigation stack.
struct RouteDestination: View {
    @Environment(\.language) private var language
    let store: BundleStore
    let labels: FactLabels
    let route: Route

    var body: some View {
        switch route {
        case .company(let id):
            if let page = CompanyPage(store: store, companyID: id) {
                CompanyPageView(store: store, page: page)
            }
        case .filing(let id):
            FilingDestination(store: store, labels: labels, filingID: id)
        case .quarterFigure(let filingID, let metric):
            if let page = QuarterPage(store: store, filingID: filingID),
               let row = page.rows.first(where: { $0.metric == metric }) {
                QuarterFigureView(store: store, page: page, row: row)
            }
        case .figure(let companyID, let metric, let fiscalYear):
            if let metric = ReportedMetric(rawValue: metric),
               let page = FigurePage(store: store, companyID: companyID, metric: metric, fiscalYear: fiscalYear)
            {
                FigureView(store: store, page: page)
            }
        case .yearCompare(let companyID, let metric, let fiscalYear):
            if let page = YearComparePage(store: store, companyID: companyID, metric: metric, fiscalYear: fiscalYear) {
                YearCompareView(store: store, page: page)
            }
        case .yearCalculation(let companyID, let metric, let fiscalYear):
            if let page = YearComparePage(store: store, companyID: companyID, metric: metric, fiscalYear: fiscalYear),
               let calculation = page.calculation
            {
                CalculationView(
                    context: PageCopy.compareContext(
                        page.company, metric: calculation.metric.name(language), basis: page.basis, language),
                    calculations: [.growth(calculation)])
            }
        case .companyCompare(let compare):
            CompanyCompareView(store: store, route: compare)
        case .companyCalculation(let compare):
            if let page = CompanyComparePage(
                store: store, companyID: compare.companyID, peerID: compare.peerID, metric: compare.metric,
                measure: compare.measure, fiscalYear: compare.fiscalYear)
            {
                CalculationView(
                    context: PageCopy.companiesContext(page.companies, language)
                        + Copy.dot + PageCopy.ratesHeading(page.chosenMeasure, metric: page.reportedMetric, language),
                    calculations: page.calculations, difference: page.difference)
            }
        case .glossary(let focus):
            GlossaryView(store: store, focus: focus)
        case .answer(let companyID, let intent):
            AnswerDestination(store: store, companyID: companyID, intent: intent)
        }
    }
}

/// A filing's page: the annual report at a glance, or an event filing's page.
struct FilingDestination: View {
    let store: BundleStore
    let labels: FactLabels
    let filingID: String

    var body: some View {
        if let annual = AnnualPage(store: store, filingID: filingID) {
            AnnualReportView(store: store, page: annual)
        } else if let quarter = QuarterPage(store: store, filingID: filingID) {
            QuarterReportView(store: store, page: quarter)
        } else if let page = FilingPage(store: store, filingID: filingID) {
            FilingPageView(store: store, page: page, labels: labels)
        }
    }
}

#if os(iOS)
/// The split view's style: in iPad portrait the sidebar and the content column lie over the
/// detail (HIG), since all three do not fit side by side; elsewhere the system's default.
private struct SplitStyle: ViewModifier {
    let overlaysDetail: Bool

    func body(content: Content) -> some View {
        if overlaysDetail {
            content.navigationSplitViewStyle(.prominentDetail)
        } else {
            content.navigationSplitViewStyle(.automatic)
        }
    }
}

/// A portrait iPad can apply SwiftUI's `.all` as a single overlay. Request the
/// primary column once the supplementary column has finished appearing.
private struct PortraitCompanyList: UIViewControllerRepresentable {
    let didOpen: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.didOpen = didOpen
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        var didOpen: (() -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let split = splitViewController, let didOpen else { return }
            self.didOpen = nil
            split.preferredDisplayMode = .twoOverSecondary
            split.show(.primary)
            didOpen()
        }
    }
}
#endif

struct PhoneTabs: View {
    enum TabID: Hashable { case companies, news, glossary }

    @Environment(\.language) private var language
    @Environment(\.tipsPaused) private var tipsPaused
    let store: BundleStore
    let labels: FactLabels
    @State private var tab: TabID = LaunchRoute.current?.tab ?? .companies
    @State private var companiesPath: [Route] = LaunchRoute.current?.companiesPath ?? []
    @State private var newsPath: [Route] = LaunchRoute.current?.newsPath ?? []

    var body: some View {
        TabView(selection: $tab) {
            Tab(language("기업", "Companies"), systemImage: "building.2", value: TabID.companies) {
                NavigationStack(path: $companiesPath) {
                    CompaniesView(store: store)
                        .navigationDestination(for: Route.self) {
                            RouteDestination(store: store, labels: labels, route: $0)
                        }
                }
                .environment(\.navigate, NavigateAction { companiesPath.append($0) })
            }
            Tab(language("소식", "News"), systemImage: "newspaper", value: TabID.news) {
                NavigationStack(path: $newsPath) {
                    NewsView(store: store)
                        .navigationDestination(for: Route.self) {
                            RouteDestination(store: store, labels: labels, route: $0)
                        }
                }
                .environment(\.navigate, NavigateAction { newsPath.append($0) })
            }
            // The glossary tab appears once the bundle holds glossary rows in the current
            // language (R-24: no tab without a real destination).
            if !store.glossary(language: language).isEmpty {
                Tab(language("용어", "Glossary"), systemImage: "book", value: TabID.glossary) {
                    NavigationStack {
                        GlossaryView(store: store, focus: LaunchRoute.current?.glossaryFocus)
                    }
                }
            }
        }
        .onChange(of: language) {
            if tab == .glossary && store.glossary(language: language).isEmpty { tab = .companies }
        }
        .onChange(of: tab, initial: true) {
            if tab == .news { FootnoteTips.countNewsVisit(paused: tipsPaused) }
        }
    }
}

struct SplitShell: View {
    @Environment(\.language) private var language
    @Environment(\.tipsPaused) private var tipsPaused
    let store: BundleStore
    let labels: FactLabels
    @State private var sidebar: SidebarView.Item?
    @State private var filingID: String?
    /// The term chosen in the glossary list, shown in the detail column.
    @State private var glossaryKey: String?
    /// The screens pushed over the filing in the detail column: figure, compare, calculation.
    @State private var detailPath: [Route]
    /// A filing or term a sidebar search opened, chosen once its sidebar item shows.
    @State private var pendingFilingID: String?
    @State private var pendingTermKey: String?
    /// Every column shows at launch. In iPad portrait the list and the company page open over
    /// the newest filing, unless the launch opens a filing or term itself; picking a filing or
    /// a term closes them over it.
    @State private var columns: NavigationSplitViewVisibility
    @State private var opensPortraitList: Bool
    /// A window taller than wide (iPad portrait). Three columns do not fit side by side there,
    /// so the leading two lie over the detail instead of hiding the company list.
    let isPortrait: Bool

    init(store: BundleStore, labels: FactLabels, isPortrait: Bool = false) {
        self.store = store
        self.labels = labels
        self.isPortrait = isPortrait
        let launch = LaunchRoute.current
        let item = launch?.sidebarItem ?? store.companies.first.map { .company($0.id) }
        let detailPath = launch?.detailPath ?? []
        _sidebar = State(initialValue: item)
        _filingID = State(initialValue: launch?.filingID ?? launch?.figureFilingID(store)
            ?? (detailPath.isEmpty ? Self.newestFiling(item, store: store) : nil))
        _glossaryKey = State(initialValue: launch?.glossaryFocus)
        _detailPath = State(initialValue: detailPath)
        let opensDetail = launch.map { $0.filingID != nil || !detailPath.isEmpty || $0.glossaryFocus != nil } ?? false
        _opensPortraitList = State(initialValue: isPortrait && !opensDetail)
        _columns = State(initialValue: isPortrait && opensDetail ? .detailOnly : .all)
    }

    /// The filing the detail column opens on when nothing is chosen, so it is never a blank
    /// pane beside the list (D124): the newest event filing of the company or of 소식. Event
    /// filings only, so opening one does not end the figure tip the way a report would.
    static func newestFiling(_ item: SidebarView.Item?, store: BundleStore) -> String? {
        switch item {
        case .company(let id): CompanyPage(store: store, companyID: id)?.filings.first?.id
        case .news: store.newsFeed.filings.first?.id
        case .glossary, nil: nil
        }
    }

    /// Pushes a screen over the filing in the detail column.
    private var pushDetail: NavigateAction {
        NavigateAction { detailPath.append($0) }
    }

    /// What the detail column shows; a new value starts a fresh detail stack.
    private var detailID: String {
        sidebar == .glossary ? "term:\(glossaryKey ?? "")" : "filing:\(filingID ?? "")"
    }

    /// A filing or term chosen in the content column. In portrait the columns over the
    /// detail close, so the choice shows.
    private func choosing(_ value: Binding<String?>) -> Binding<String?> {
        Binding {
            value.wrappedValue
        } set: {
            value.wrappedValue = $0
            detailPath = []
            if isPortrait { columns = .detailOnly }
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(store: store, selection: $sidebar, open: open)
        } content: {
            content
                #if os(iOS)
                .background {
                    if opensPortraitList {
                        PortraitCompanyList { opensPortraitList = false }
                            .frame(width: 0, height: 0)
                            .accessibilityHidden(true)
                    }
                }
                #endif
                .environment(\.filingSelection, choosing($filingID))
                // Wide enough for a company's large title on iPad ("Samsung Electronics").
                .navigationSplitViewColumnWidth(min: 360, ideal: 420)
        } detail: {
            NavigationStack(path: $detailPath) {
                Group {
                    if sidebar == .glossary {
                        if let glossaryKey,
                           let entry = store.glossaryEntry(termKey: glossaryKey, language: language) {
                            GlossaryDetailView(entry: entry)
                        } else {
                            placeholder("book", Copy.chooseTerm(language))
                        }
                    } else if let filingID, store.filing(id: filingID) != nil {
                        FilingDestination(store: store, labels: labels, filingID: filingID)
                    } else if case .company(let companyID)? = sidebar, let intent = AskSelection.intent(filingID) {
                        AnswerDestination(store: store, companyID: companyID, intent: intent)
                    } else if case .company(let companyID)? = sidebar, let part = SummarySelection(filingID),
                              let summary = CompanyAnswerer.summary(store: store, companyID: companyID),
                              let route = part.route(summary, companyID: companyID) {
                        RouteDestination(store: store, labels: labels, route: route)
                    } else {
                        placeholder("doc.text", language("공시를 고르면 여기에 보여 줘요", "Choose a filing to see it here"))
                    }
                }
                .navigationDestination(for: Route.self) {
                    // A pushed screen in the detail column does not inherit the stack's
                    // environment on iPad, so it gets the same values again; without
                    // `navigate`, Compare with last year on a pushed figure did nothing.
                    RouteDestination(store: store, labels: labels, route: $0)
                        .environment(\.showsLanguageButton, false)
                        .environment(\.navigate, pushDetail)
                }
            }
            .id(detailID)
            .environment(\.showsLanguageButton, false)
            .environment(\.navigate, pushDetail)
        }
        // A new sidebar item starts the detail column over on its newest filing; a new filing
        // or term clears what was pushed over the old one.
        .onChange(of: sidebar) {
            filingID = pendingFilingID ?? Self.newestFiling(sidebar, store: store)
            glossaryKey = pendingTermKey
            pendingFilingID = nil
            pendingTermKey = nil
            detailPath = []
        }
        #if os(macOS)
        // One language button for the window, at the trailing end of its toolbar; the
        // columns show none (2026-11-26 review, issue 8).
        .environment(\.showsLanguageButton, false)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { LanguageButton() }
        }
        #endif
        .onChange(of: sidebar, initial: true) {
            if sidebar == .news { FootnoteTips.countNewsVisit(paused: tipsPaused) }
        }
        #if os(iOS)
        .modifier(SplitStyle(overlaysDetail: isPortrait))
        // Turned to landscape, every column shows again; turned to portrait, the detail shows
        // with the list a tap away.
        .onChange(of: isPortrait) {
            opensPortraitList = false
            columns = isPortrait ? .detailOnly : .all
        }
        #endif
        .onChange(of: filingID) { detailPath = [] }
        .onChange(of: glossaryKey) { detailPath = [] }
        .onChange(of: language) {
            if sidebar == .glossary && store.glossary(language: language).isEmpty {
                sidebar = store.companies.first.map { .company($0.id) }
            }
        }
    }

    /// A search result from the sidebar: a filing opens on its company's page, a term in
    /// the glossary.
    private func open(_ route: Route) {
        switch route {
        case .filing(let id):
            guard let filing = store.filing(id: id) else { return }
            let item = SidebarView.Item.company(filing.companyID)
            if sidebar == item {
                filingID = id
            } else {
                pendingFilingID = id
                sidebar = item
            }
        case .glossary(let key):
            if sidebar == .glossary {
                glossaryKey = key
            } else {
                pendingTermKey = key
                sidebar = .glossary
            }
        default:
            return
        }
        detailPath = []
        if isPortrait { columns = .detailOnly }
    }

    @ViewBuilder private var content: some View {
        switch sidebar {
        case .company(let id):
            if let page = CompanyPage(store: store, companyID: id) {
                CompanyPageView(store: store, page: page)
                    .id(id)
            }
        case .news:
            NewsView(store: store, updateDetail: { filingID = $0 },
                     initialFilingID: LaunchRoute.current?.tab == .news ? LaunchRoute.current?.filingID : nil)
        case .glossary:
            GlossaryView(store: store)
                .environment(\.glossarySelection, choosing($glossaryKey))
        case nil:
            Text(words: language("왼쪽에서 기업을 고르세요", "Choose a company on the left"))
                .foregroundStyle(Theme.muted)
        }
    }

    private func placeholder(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            Text(words: text)
                .font(.body)
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}
