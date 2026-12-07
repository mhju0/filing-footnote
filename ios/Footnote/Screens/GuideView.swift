import FootnoteKit
import SwiftUI

/// The first-run guide (owner picks q1 A and D; two pages since D128): the real company page
/// scaled down, then a figure with its source, each over its title and body. Skip on every
/// page, page dots, Next, and 시작하기 / Get started on the last page. A full-screen cover on
/// iPhone, a fixed-size sheet on iPad and Mac (`GuidePresentation`).
struct GuideView: View {
    @Environment(\.language) private var language
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let store: BundleStore
    let finish: () -> Void
    @State private var page = GuideLaunch.current.startPage
    /// Keeps keyboard focus in the guide, for the arrow keys on Mac and with an iPad keyboard.
    @FocusState private var focused: Bool

    private let pages = GuideCopy.pages
    private var isLast: Bool { page == pages.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // The same globe button as the navigation bar's, so the guide can be read
                // in either language before the app opens (D124).
                LanguageButton()
                    .accessibilityIdentifier("guide-language")
                Spacer()
                Button(GuideCopy.skip(language), action: finish)
                    .font(.body)
                    .foregroundStyle(Theme.pine)
                    .frame(minWidth: Theme.minTarget, minHeight: Theme.minTarget)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("guide-skip")
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
            pager
            VStack(spacing: 12) {
                dots
                ActionButton(title: isLast ? GuideCopy.start(language) : GuideCopy.next(language), primary: true) {
                    if isLast { finish() } else { go(to: page + 1) }
                }
                .accessibilityIdentifier(isLast ? "guide-start" : "guide-next")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .background(Theme.background)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.leftArrow) { go(to: page - 1); return .handled }
        .onKeyPress(.rightArrow) { go(to: page + 1); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide")
    }

    @ViewBuilder private var pager: some View {
        #if os(iOS)
        // Swipe pages; the dots and Next move with the same animation.
        TabView(selection: $page) {
            ForEach(pages.indices, id: \.self) { index in
                GuidePage(store: store, page: pages[index]).tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        #else
        // `.page` is unavailable on macOS: one page at a time, moved by the dots, Next and
        // the arrow keys.
        GuidePage(store: store, page: pages[page])
            .id(page)
            .transition(reduceMotion ? .opacity : .push(from: .trailing))
        #endif
    }

    /// One dot per page; a dot jumps to its page. VoiceOver reads the dots as one adjustable
    /// element: "페이지 1/2".
    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(pages.indices, id: \.self) { index in
                Button {
                    go(to: index)
                } label: {
                    Circle()
                        .fill(index == page ? Theme.pine : Theme.muted.opacity(0.4))
                        .frame(width: 8, height: 8)
                        .frame(width: Theme.minTarget, height: Theme.minTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(GuideCopy.position(index, of: pages.count, language))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GuideCopy.position(page, of: pages.count, language))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: go(to: page + 1)
            case .decrement: go(to: page - 1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("guide-dots")
    }

    private func go(to index: Int) {
        guard pages.indices.contains(index), index != page else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { page = index }
    }
}

/// One page: the art pinned at the top, then the title and the body (D128). At large text
/// sizes the text scrolls under the art, its scroll bar shown and flashed when the page
/// appears, and Next stays pinned below it. At accessibility text sizes the art, drawn at a
/// fixed size and hidden from VoiceOver, gives its room to the text.
private struct GuidePage: View {
    @Environment(\.language) private var language
    @Environment(\.dynamicTypeSize) private var typeSize
    let store: BundleStore
    let page: GuideCopy.Page

    var body: some View {
        VStack(spacing: 16) {
            if !typeSize.isAccessibilitySize {
                switch page.art {
                case .companyPage: CompanyPreview(store: store)
                case .figureSource: FigureSourcePreview(store: store)
                }
            }
            ScrollView {
                VStack(spacing: 10) {
                    Text(words: wrapping(page.title(language)))
                        .font(.title2.bold())
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(words: wrapping(page.body(language)))
                        .font(.body)
                        .foregroundStyle(Theme.muted)
                    if page.art == .companyPage {
                        Text(words: wrapping(GuideCopy.scope(companies: store.companies.count, language)))
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                                .padding(.top, 4)
                            .accessibilityIdentifier("guide-scope")
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
                .padding(.horizontal, 28)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.visible)
            .scrollIndicatorsFlash(onAppear: true)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.top, 8)
    }

    private func wrapping(_ text: String) -> String {
        typeSize.isAccessibilitySize ? text : GuideCopy.wrapping(text)
    }
}

/// Page two: one figure, as the figure screen shows it, with the filing it came from. Drawn
/// by the app's own parts at a fixed text size from the first company with a yearly figure,
/// so it follows the language, the appearance and the data. A picture: VoiceOver reads the page's
/// text instead.
private struct FigureSourcePreview: View {
    @Environment(\.language) private var language
    let store: BundleStore

    /// The newest revenue (else the first metric with a figure) of the first such company.
    private var figure: (page: FigurePage, current: Figure, source: Filing)? {
        for company in store.companies {
            let figures = store.figures.filter { $0.companyID == company.id }
            for metric in [ReportedMetric.revenue] + ReportedMetric.allCases {
                guard let year = figures.filter({ $0.metric == metric }).map(\.fiscalYear).max(),
                      let page = FigurePage(store: store, companyID: company.id, metric: metric, fiscalYear: year),
                      let current = page.current, let source = page.source(of: current)
                else { continue }
                return (page, current, source)
            }
        }
        return nil
    }

    var body: some View {
        if let figure {
            VStack(alignment: .leading, spacing: 6) {
                Text(words: PageCopy.figureContext(
                    figure.page.company, basis: figure.page.basis, fiscalYear: figure.page.fiscalYear, language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                Text(words: figure.page.metric.name(language))
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                BigValue(text: PageCopy.headline(figure.current, language))
                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 6)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "doc.text")
                        .foregroundStyle(Theme.pine)
                    // Two halves (`출처: 2025년 사업보고서 ·` / `2026년 3월 12일 공시`), so `공시`
                    // never sits alone on the second line.
                    BalancedText(text: PageCopy.source(figure.source, language))
                        .foregroundStyle(Theme.ink)
                }
                .font(.footnote)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(width: 300, alignment: .leading)
            .background(Theme.surface, in: shape)
            .overlay { shape.strokeBorder(Theme.line) }
            .dynamicTypeSize(.large)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }
}

/// Page one: the real company page, drawn by the app's own views at a fixed text size and
/// scaled down, so it always matches the language, the appearance and the data. It is a
/// picture: no taps, no tips, and VoiceOver reads the page's text instead.
private struct CompanyPreview: View {
    let store: BundleStore

    /// The page is drawn at a mini's width, then scaled.
    private static let width: CGFloat = 375
    private static let height: CGFloat = 420
    private static let scale: CGFloat = 0.68

    /// The first company with a quarterly or annual report, so the crop shows a figure.
    private var page: CompanyPage? {
        store.companies.lazy
            .compactMap { CompanyPage(store: store, companyID: $0.id) }
            .first { $0.quarterReport != nil || !$0.periodicReports.isEmpty }
    }

    var body: some View {
        if let page {
            NavigationStack {
                CompanyPageView(store: store, page: page)
            }
            .environment(\.showsLanguageButton, false)
            .environment(\.tipsPaused, true)
            .environment(\.drawsTitleInList, true)
            // The approved preview shows the fixed questions only, on every device (D108).
            .environment(\.questionRouter, nil)
            .dynamicTypeSize(.large)
            .frame(width: Self.width, height: Self.height)
            .scaleEffect(Self.scale, anchor: .topLeading)
            .frame(width: Self.width * Self.scale, height: Self.height * Self.scale, alignment: .topLeading)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.line) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }
}

/// Presents the guide over the app: a full-screen cover on iPhone, a sheet of fixed size on
/// iPad and Mac. However it closes, it counts as seen. Tips wait while it is up.
struct GuidePresentation: ViewModifier {
    @Bindable var guide: GuideModel
    let store: BundleStore
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    func body(content: Content) -> some View {
        content
            .environment(\.tipsPaused, guide.isPresented)
            #if os(iOS)
            .fullScreenCover(isPresented: shown(compact: true), onDismiss: guide.finish) { guideView }
            .sheet(isPresented: shown(compact: false), onDismiss: guide.finish) {
                guideView.presentationSizing(.form)
            }
            #else
            .sheet(isPresented: $guide.isPresented, onDismiss: guide.finish) {
                guideView.frame(width: 520, height: 620)
            }
            #endif
            .onChange(of: guide.isPresented, initial: true) {
                FootnoteTips.guideDone = !guide.isPresented
            }
    }

    private var guideView: some View {
        GuideView(store: store, finish: guide.finish)
    }

    #if os(iOS)
    private func shown(compact: Bool) -> Binding<Bool> {
        Binding(
            get: { guide.isPresented && (sizeClass == .compact) == compact },
            set: { if !$0 { guide.isPresented = false } })
    }
    #endif
}
