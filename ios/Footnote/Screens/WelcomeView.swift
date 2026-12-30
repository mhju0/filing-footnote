import FootnoteKit
import SwiftUI

/// The first-visit welcome page (D137, simple5 `welcome`): what the app does in three
/// promises, the no-advice line among them, then a picker for the companies to follow and a
/// button to continue. It replaces the onboarding guide and tips. A full-screen cover on
/// iPhone, a form-sized sheet on iPad and Mac (`WelcomePresentation`).
struct WelcomeView: View {
    @Environment(\.language) private var language
    @Environment(FollowedCompanies.self) private var following
    let store: BundleStore
    let finish: () -> Void
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 20

    private var picked: Int { store.companies.filter { following.ids.contains($0.id) }.count }

    var body: some View {
        List {
            Section {
                header
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            picker(language("한국", "Korea"), regulator: .dart)
            picker(language("미국", "United States"), regulator: .sec)
        }
        .groupedScreen()
        .safeAreaInset(edge: .bottom) {
            ActionButton(title: WelcomeCopy.start(picked: picked, language), primary: true, action: finish)
                .accessibilityIdentifier("welcome-start")
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.bar)
        }
        .modifier(LanguageBar())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("welcome")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: "Footnote")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.companyInk)
            Text(words: WelcomeCopy.title(language))
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("welcome-title")
            VStack(alignment: .leading, spacing: 14) {
                ForEach(WelcomeCopy.promises, id: \.symbol) { promise in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: promise.symbol)
                            .font(.body)
                            .foregroundStyle(Theme.pine)
                            .frame(width: max(28, symbolWidth))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(words: promise.title(language))
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Text(words: promise.detail(language))
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(words: language("어떤 회사가 궁금하세요?", "Which companies interest you?"))
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(words: language("나중에 언제든 바꿀 수 있어요.", "You can change this any time."))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.top, 8)
        }
    }

    private func picker(_ title: String, regulator: Regulator) -> some View {
        let companies = store.companies.filter { $0.regulator == regulator }
            .sorted { CompanyOrder.namePrecedes($0, $1, language: language) }
        return Section {
            ForEach(companies) { company in
                let on = following.ids.contains(company.id)
                Button { following.toggle(company.id) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            CompanyName(company: company)
                            Text(verbatim: company.ticker)
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(on ? Theme.pine : Theme.muted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: Theme.minTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Theme.surface)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(company.spokenName(language) + ", " + company.ticker)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("welcome-pick-\(company.id)")
            }
        } header: {
            SectionTitle(title).accessibilityAddTraits(.isHeader)
        }
    }
}

/// The language button over the welcome. From version 26 the bar fades the text that passes
/// under it, where an opaque strip cut through the letters.
private struct LanguageBar: ViewModifier {
    func body(content: Content) -> some View {
        let button = LanguageButton()
            .accessibilityIdentifier("welcome-language")
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .frame(maxWidth: .infinity, alignment: .trailing)
        if #available(iOS 26.0, macOS 26.0, *) {
            content.safeAreaBar(edge: .top, alignment: .trailing, spacing: 0) { button }
        } else {
            content.safeAreaInset(edge: .top, alignment: .trailing, spacing: 0) {
                button.background(Theme.background)
            }
        }
    }
}

/// The welcome page's words, from simple5 `welcome`.
enum WelcomeCopy {
    struct Promise {
        let symbol: String
        let ko: (title: String, detail: String)
        let en: (title: String, detail: String)

        func title(_ language: Language) -> String { language(ko.title, en.title) }
        func detail(_ language: Language) -> String { language(ko.detail, en.detail) }
    }

    static func title(_ language: Language) -> String {
        language("회사가 낸 공시를\n쉬운 말로 읽어드려요", "Company filings,\nin plain words")
    }

    static let promises = [
        Promise(symbol: "text.bubble",
                ko: ("한두 문장으로 정리해요", "어려운 공시를 누구나 읽을 수 있게 바꿨어요."),
                en: ("One or two plain sentences", "Each filing, rewritten so anyone can read it.")),
        Promise(symbol: "quote.opening",
                ko: ("모든 문장에 근거가 있어요", "누르면 공시 원문의 그 문장이 보여요."),
                en: ("Every sentence has its source", "Tap it to see the exact words in the filing.")),
        Promise(symbol: "lock",
                ko: ("사라, 팔라 하지 않아요", "회사가 밝힌 내용과 숫자만 전해요."),
                en: ("No buy or sell advice", "Only what the company said, and its numbers.")),
    ]

    /// `3개 회사로 시작하기`, or `둘러보기` when none is picked.
    static func start(picked: Int, _ language: Language) -> String {
        guard picked > 0 else { return language("둘러보기", "Just look around") }
        return language("\(picked)개 회사로 시작하기", "Start with \(picked) \(picked == 1 ? "company" : "companies")")
    }
}

/// Presents the welcome over the app: a full-screen cover on iPhone, a sheet on iPad and
/// Mac. However it closes, it counts as seen (`GuideModel`, key `guideSeen`).
struct WelcomePresentation: ViewModifier {
    @Bindable var guide: GuideModel
    let store: BundleStore
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .fullScreenCover(isPresented: shown(compact: true), onDismiss: guide.finish) { welcome }
            .sheet(isPresented: shown(compact: false), onDismiss: guide.finish) {
                welcome.presentationSizing(.form)
            }
            #else
            .sheet(isPresented: $guide.isPresented, onDismiss: guide.finish) {
                welcome.frame(width: 520, height: 720)
            }
            #endif
    }

    private var welcome: some View {
        WelcomeView(store: store, finish: guide.finish)
    }

    #if os(iOS)
    private func shown(compact: Bool) -> Binding<Bool> {
        Binding(
            get: { guide.isPresented && (sizeClass == .compact) == compact },
            set: { if !$0 { guide.isPresented = false } })
    }
    #endif
}
