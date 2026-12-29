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
                    .modifier(WelcomePresentation(guide: guide, store: store))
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
                    SplitShell(store: store, labels: labels,
                               isPortrait: Self.isPortrait(size: window.size, safeArea: window.safeAreaInsets))
                }
            }
        }
        #else
        SplitShell(store: store, labels: labels)
        #endif
    }

    /// SwiftUI's size leaves out the safe area, and an open keyboard is part of it: without the
    /// insets a 13-inch iPad in portrait counted as wider than tall while someone typed.
    static func isPortrait(size: CGSize, safeArea: EdgeInsets) -> Bool {
        size.height + safeArea.top + safeArea.bottom > size.width + safeArea.leading + safeArea.trailing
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
        case .companyFilings(let id):
            if let page = CompanyPage(store: store, companyID: id) {
                CompanyFilingsView(store: store, page: page)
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
/// detail (HIG), since all three do not fit side by side; in landscape they stand beside it.
///
/// One style for both, so that a turn keeps the columns. An `if` between the two system styles
/// built them again, without the search text and the chosen filter.
/// `AnyView`, because the two bodies are the same view only at run time (D144).
private struct TurningStyle: NavigationSplitViewStyle {
    let overlaysDetail: Bool

    func makeBody(configuration: Configuration) -> some View {
        overlaysDetail
            ? AnyView(ProminentDetailNavigationSplitViewStyle().makeBody(configuration: configuration))
            : AnyView(BalancedNavigationSplitViewStyle().makeBody(configuration: configuration))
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
    enum TabID: Hashable { case mine, filings, find }

    @Environment(\.language) private var language
    let store: BundleStore
    let labels: FactLabels
    @State private var tab: TabID = LaunchRoute.current?.tab ?? (LaunchRoute.searchQuery == nil ? .mine : .find)
    @State private var minePath: [Route] = []
    @State private var filingsPath: [Route] = LaunchRoute.current?.newsPath ?? []
    @State private var findPath: [Route] = LaunchRoute.current?.findPath ?? []

    var body: some View {
        // Three tabs, each with its own stack, so Back returns to the screen the reader came
        // from within that tab (ADR 0013).
        TabView(selection: $tab) {
            Tab(language("내 회사", "My companies"), systemImage: "star", value: TabID.mine) {
                NavigationStack(path: $minePath) {
                    MyCompaniesView(store: store, openFind: { tab = .find })
                        .navigationDestination(for: Route.self) {
                            RouteDestination(store: store, labels: labels, route: $0)
                        }
                }
                .environment(\.navigate, NavigateAction { minePath.append($0) })
            }
            Tab(language("공시", "Filings"), systemImage: "doc.text", value: TabID.filings) {
                NavigationStack(path: $filingsPath) {
                    FilingsView(store: store)
                        .navigationDestination(for: Route.self) {
                            RouteDestination(store: store, labels: labels, route: $0)
                        }
                }
                .environment(\.navigate, NavigateAction { filingsPath.append($0) })
            }
            Tab(language("찾기", "Find"), systemImage: "magnifyingglass", value: TabID.find) {
                NavigationStack(path: $findPath) {
                    FindView(store: store)
                        .navigationDestination(for: Route.self) {
                            RouteDestination(store: store, labels: labels, route: $0)
                        }
                }
                .environment(\.navigate, NavigateAction { findPath.append($0) })
            }
        }
        .environment(\.openPages, OpenPages { [tab, minePath, filingsPath, findPath] })
    }
}

struct SplitShell: View {
    @Environment(\.language) private var language
    let store: BundleStore
    let labels: FactLabels
    @State private var sidebar: SidebarView.Item?
    /// The screens pushed in the content column: a company page, the glossary.
    @State private var contentPath: [Route]
    /// The filing in the detail column. Whoever sets it, or `glossaryKey`, sets `detailPath` too.
    @State private var filingID: String?
    /// 공시 under a company page: the filing chosen there with the screens pushed over it, and
    /// the filing Back shows (ADR 0013), another one only while the list is without the chosen.
    @State private var covered: (chosen: String?, pushed: [Route], shown: String?)?
    /// The term chosen in the glossary list, shown in the detail column.
    @State private var glossaryKey: String?
    /// The screens pushed over the filing in the detail column: figure, compare, calculation.
    @State private var detailPath: [Route]
    /// What a search result in 찾기 opens: its pushed screens, the filing or the term.
    @State private var pendingPath: [Route]?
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
    /// `isPortrait` for a choice that arrives later: a typed question can be answered after
    /// the iPad was turned.
    @State private var closesOnChoice: Bool
    /// How often a filing or a term was chosen. The one that is open already can be chosen
    /// again: in portrait that closes the columns over it, and no page changes.
    @State private var choices = 0

    init(store: BundleStore, labels: FactLabels, isPortrait: Bool = false) {
        self.store = store
        self.labels = labels
        self.isPortrait = isPortrait
        _closesOnChoice = State(initialValue: isPortrait)
        let launch = LaunchRoute.current
        let item: SidebarView.Item = launch?.sidebarItem ?? (LaunchRoute.searchQuery == nil ? .mine : .find)
        let path = item == .find ? launch?.splitFindPath ?? [] : []
        let detailPath = launch?.detailPath ?? []
        _sidebar = State(initialValue: item)
        _contentPath = State(initialValue: path)
        _filingID = State(initialValue: launch?.filingID ?? launch?.figureFilingID(store)
            ?? (detailPath.isEmpty ? Self.newestFiling(item, path: path, store: store) : nil))
        _glossaryKey = State(initialValue: launch?.glossaryFocus)
        _detailPath = State(initialValue: detailPath)
        let opensDetail = launch.map { $0.filingID != nil || !detailPath.isEmpty || $0.glossaryFocus != nil } ?? false
        _opensPortraitList = State(initialValue: isPortrait && !opensDetail)
        _columns = State(initialValue: isPortrait && opensDetail ? .detailOnly : .all)
    }

    /// The filing the detail column opens on when nothing is chosen, so it is never a blank
    /// pane beside the list (D124): the newest event filing of the open company or of 공시.
    static func newestFiling(_ item: SidebarView.Item?, path: [Route], store: BundleStore) -> String? {
        if let id = companyID(in: path) { return CompanyPage(store: store, companyID: id)?.filings.first?.id }
        return item == .filings ? store.newsFeed.filings.first?.id : nil
    }

    /// The company a pushed company page shows.
    static func companyID(in path: [Route]) -> String? {
        for route in path.reversed() {
            switch route {
            case .company(let id), .companyFilings(let id): return id
            default: continue
            }
        }
        return nil
    }

    private static func showsGlossary(_ path: [Route]) -> Bool {
        path.contains { if case .glossary = $0 { true } else { false } }
    }

    private var openCompanyID: String? { Self.companyID(in: contentPath) }
    private var showsGlossary: Bool { Self.showsGlossary(contentPath) }

    /// Pushes a page over the content column's list.
    private var pushContent: NavigateAction {
        NavigateAction {
            if contentPath.isEmpty { covered = (filingID, detailPath, filingID) }
            contentPath.append($0)
        }
    }

    /// Pushes a screen over the filing in the detail column.
    private var pushDetail: NavigateAction {
        NavigateAction { detailPath.append($0) }
    }

    /// What the detail column shows; a new value starts a fresh detail stack.
    private var detailID: String {
        showsGlossary ? "term:\(glossaryKey ?? "")" : "filing:\(filingID ?? "")"
    }

    /// The screens pushed over the filing or term `id`. A stack that gives way to the next one
    /// empties its path on the Mac, which must not reach the screens over the new filing.
    private func pages(over id: String) -> Binding<[Route]> {
        Binding { detailPath } set: { if id == detailID { detailPath = $0 } }
    }

    /// A filing or term chosen in the content column. In portrait the columns over the
    /// detail close, so the choice shows.
    private func choosing(_ value: Binding<String?>) -> Binding<String?> {
        Binding {
            value.wrappedValue
        } set: {
            value.wrappedValue = $0
            detailPath = []
            choices += 1
            if closesOnChoice { columns = .detailOnly }
        }
    }

    /// The filing 공시's list falls back to once it no longer holds the chosen one. A company
    /// page stays open in either column while its company is added or taken out, which changes
    /// the list as well.
    private func followList(_ id: String?, keepsCompanyPage: Bool) {
        if !contentPath.isEmpty {
            covered?.shown = id
        } else if filingID != id, !keepsCompanyPage || Self.companyID(in: detailPath) == nil {
            filingID = id
            detailPath = []
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(selection: $sidebar)
        } content: {
            NavigationStack(path: $contentPath) {
                content
                    .navigationDestination(for: Route.self) { route in
                        RouteDestination(store: store, labels: labels, route: route)
                            .environment(\.filingSelection, choosing($filingID))
                            .environment(\.glossarySelection, choosing($glossaryKey))
                            .environment(\.navigate, pushContent)
                            .windowBackButton(shows: detailPath.isEmpty)
                    }
            }
            #if os(iOS)
            .background {
                if opensPortraitList {
                    PortraitCompanyList { opensPortraitList = false }
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }
            }
            #endif
            // Under a company page the list keeps its own choice: adding the company there
            // changes the list, and the detail must not follow it.
            .environment(\.filingSelection, contentPath.isEmpty ? choosing($filingID) : .constant(covered?.chosen))
            .environment(\.glossarySelection, choosing($glossaryKey))
            .environment(\.navigate, pushContent)
            // Wide enough for a company's large title on iPad ("Samsung Electronics").
            .navigationSplitViewColumnWidth(min: 360, ideal: 420)
        } detail: {
            NavigationStack(path: pages(over: detailID)) {
                Group {
                    if showsGlossary {
                        if let glossaryKey,
                           let entry = store.glossaryEntry(termKey: glossaryKey, language: language) {
                            GlossaryDetailView(entry: entry)
                        } else {
                            placeholder("book", Copy.chooseTerm(language))
                        }
                    } else if let filingID, store.filing(id: filingID) != nil {
                        FilingDestination(store: store, labels: labels, filingID: filingID)
                    } else if let companyID = openCompanyID, let intent = AskSelection.intent(filingID) {
                        AnswerDestination(store: store, companyID: companyID, intent: intent)
                    } else if let companyID = openCompanyID, let part = SummarySelection(filingID),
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
                        .windowBackButton()
                }
            }
            .id(detailID)
            .environment(\.showsLanguageButton, false)
            .environment(\.navigate, pushDetail)
        }
        .environment(\.openPages, OpenPages { [choices, contentPath, filingID, detailPath] })
        // A new sidebar item starts the content column over, and the detail column on its
        // newest filing.
        .onChange(of: sidebar) {
            let target = pendingPath ?? []
            pendingPath = nil
            contentPath = target
            covered = nil
            if target.isEmpty {
                filingID = Self.newestFiling(sidebar, path: [], store: store)
                glossaryKey = nil
                pendingFilingID = nil
                pendingTermKey = nil
            }
            detailPath = []
        }
        // A company page or the glossary pushed or popped in the content column: the detail
        // shows the company's newest filing, or the chosen term. Back to 공시 shows what was
        // open there.
        .onChange(of: contentPath) { old, new in
            var pushed: [Route] = []
            if let id = Self.companyID(in: new) {
                if Self.companyID(in: old) != id || pendingFilingID != nil {
                    filingID = pendingFilingID ?? Self.newestFiling(sidebar, path: new, store: store)
                }
            } else if Self.companyID(in: old) != nil {
                filingID = covered?.shown ?? Self.newestFiling(sidebar, path: new, store: store)
                if let covered, covered.shown == covered.chosen { pushed = covered.pushed }
                covered = nil
            }
            glossaryKey = Self.showsGlossary(new) ? pendingTermKey ?? glossaryKey : nil
            pendingFilingID = nil
            pendingTermKey = nil
            detailPath = pushed
        }
        #if os(macOS)
        // One language button for the window, at the trailing end of its toolbar; the
        // columns show none (2026-11-26 review, issue 8).
        .environment(\.showsLanguageButton, false)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { LanguageButton() }
        }
        #endif
        #if os(iOS)
        .navigationSplitViewStyle(TurningStyle(overlaysDetail: isPortrait))
        // Turned to landscape, every column shows again; turned to portrait, the detail shows
        // with the list a tap away.
        .onChange(of: isPortrait) {
            closesOnChoice = isPortrait
            opensPortraitList = false
            columns = isPortrait ? .detailOnly : .all
        }
        #endif
        .onChange(of: language) {
            if showsGlossary && store.glossary(language: language).isEmpty {
                contentPath.removeAll { if case .glossary = $0 { true } else { false } }
            }
        }
    }

    /// A search result in 찾기: a filing opens on its company's page, a term in the glossary.
    private func open(_ route: Route) {
        let target: [Route]
        switch route {
        case .filing(let id):
            guard let filing = store.filing(id: id) else { return }
            target = [.company(filing.companyID)]
            pendingFilingID = id
        case .glossary(let key):
            target = [.glossary(nil)]
            pendingTermKey = key
        default:
            return
        }
        if sidebar == .find {
            // The same path again does not change it, so the choice is applied directly.
            let unchanged = contentPath == target
            contentPath = target
            if unchanged {
                if let id = pendingFilingID { filingID = id }
                if let key = pendingTermKey { glossaryKey = key }
                pendingFilingID = nil
                pendingTermKey = nil
            }
        } else {
            pendingPath = target
            sidebar = .find
        }
        detailPath = []
        if isPortrait { columns = .detailOnly }
    }

    @ViewBuilder private var content: some View {
        switch sidebar {
        case .mine:
            MyCompaniesView(store: store, openFind: { sidebar = .find })
        case .filings:
            FilingsView(store: store,
                     updateDetail: { followList($0, keepsCompanyPage: $1) },
                     initialFilingID: LaunchRoute.current?.tab == .filings ? LaunchRoute.current?.filingID : nil)
        case .find:
            FindView(store: store, open: open)
        case nil:
            Text(words: language("왼쪽에서 고르세요", "Choose an item on the left"))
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

#if os(macOS)
/// Dismisses its page. Shortening the path instead would leave the row that opened the page
/// selected, and a second click on that row would do nothing.
private struct WindowBackButton: View {
    @Environment(\.language) private var language
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button(language("뒤로", "Back"), systemImage: "chevron.backward") { dismiss() }
    }
}
#endif

private extension View {
    /// The Mac's columns share one toolbar, where a second system Back button stops the app, so
    /// each page brings its own (D143). `shows` is false while a newer page has the button.
    func windowBackButton(shows: @autoclosure () -> Bool = true) -> some View {
        #if os(macOS)
        navigationBarBackButtonHidden()
            .toolbar {
                if shows() {
                    ToolbarItem(placement: .navigation) { WindowBackButton() }
                }
            }
        #else
        self
        #endif
    }
}
