import FootnoteKit
import SwiftUI

/// The first-run guide (design direction 8, owner picks q1 A, D and reopen A): four intro
/// pages shown once, on the very first launch. Start, Skip or closing the sheet marks the
/// guide seen; quitting the app mid-guide does not, so it shows again on the next launch.
/// It reopens from the bottom of 용어 / Glossary and from the Help menu.
@MainActor @Observable final class GuideModel {
    static let seenKey = "guideSeen"

    var isPresented: Bool
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, launch: GuideLaunch = .current) {
        self.defaults = defaults
        if launch.resetsGuide { defaults.removeObject(forKey: Self.seenKey) }
        isPresented = !launch.skipsGuideAndTips && !defaults.bool(forKey: Self.seenKey)
    }

    var hasBeenSeen: Bool { defaults.bool(forKey: Self.seenKey) }

    func reopen() { isPresented = true }

    func finish() {
        defaults.set(true, forKey: Self.seenKey)
        isPresented = false
    }
}

/// Debug launch arguments for the guide and the tips. Release builds ignore them.
/// - `-FootnoteSkipGuideAndTips`: no guide and no tips on this launch (UI tests and the
///   screenshot script). The guide is not marked seen.
/// - `-FootnoteResetGuide`: forgets that the guide was seen, so it shows on this launch.
/// - `-FootnoteResetTips`: clears TipKit's datastore before it is configured.
/// - `-FootnoteShowAllTips`: shows every tip whatever its rules (still not while the guide
///   is up).
/// - `-FootnoteGuidePage <n>`: opens the guide on page n (1 or 2), for screenshots.
struct GuideLaunch: Sendable {
    var skipsGuideAndTips = false
    var resetsGuide = false
    var resetsTips = false
    var showsAllTips = false
    var startPage = 0

    init(arguments: [String], isDebugBuild: Bool) {
        guard isDebugBuild else { return }
        skipsGuideAndTips = arguments.contains("-FootnoteSkipGuideAndTips")
        resetsGuide = arguments.contains("-FootnoteResetGuide")
        resetsTips = arguments.contains("-FootnoteResetTips")
        showsAllTips = arguments.contains("-FootnoteShowAllTips")
        if let index = arguments.firstIndex(of: "-FootnoteGuidePage"), index + 1 < arguments.count,
           let page = Int(arguments[index + 1]), GuideCopy.pages.indices.contains(page - 1) {
            startPage = page - 1
        }
    }

    static let current = GuideLaunch(
        arguments: ProcessInfo.processInfo.arguments, isDebugBuild: Library.isDebugBuild)
}

/// The guide's copy. The first line of each page is its title, the rest its body. D120 cut
/// the four owner-approved pages (2026-11-26, `onboarding-tips` decisions, p1 to p4) to two
/// without rewording them: page one is p1's title over p3's body, page two is p2. The
/// scope line under page one is new and awaits the owner.
enum GuideCopy {
    struct Page: Sendable, Equatable {
        /// What a page shows above its text, drawn by the app's own views from the bundle.
        enum Art: Sendable, Equatable {
            /// The company page, scaled down.
            case companyPage
            /// A figure with the filing it came from.
            case figureSource
        }

        let ko: String
        let en: String
        let art: Art

        func title(_ language: Language) -> String { lines(language).title }
        func body(_ language: Language) -> String { lines(language).body }

        private func lines(_ language: Language) -> (title: String, body: String) {
            let text = language(ko, en)
            let parts = text.split(separator: "\n", maxSplits: 1).map(String.init)
            return (parts[0], parts.count > 1 ? parts[1] : "")
        }
    }

    static let pages: [Page] = [
        Page(
            ko: "공시를 쉬운 말로\n기업을 고르면 맨 위에 최근 실적이 보여요. 그 아래 질문을 누르면 공시에 나온 답을, 더 아래에서는 최근 공시를 볼 수 있어요.",
            en: "Company filings in plain words\nPick a company to see its latest results at the top. Below them, tap a question to see what the filings say, then browse recent filings.",
            art: .companyPage),
        Page(
            ko: "숫자는 공시에서 그대로\n모든 숫자는 DART와 SEC에 낸 공시에서 가져와요. 숫자를 누르면 어느 공시에서 왔는지 볼 수 있어요. Footnote는 투자 조언을 하지 않아요.",
            en: "Every number comes from a filing\nFigures come from filings made to DART and the SEC. Tap a number to see which filing it came from. Footnote gives no investment advice.",
            art: .figureSource),
    ]

    /// Under page one's body (D120, proposed): what the app covers. The count comes from the
    /// bundle.
    static func scope(companies: Int, _ language: Language) -> String {
        language(
            "한국과 미국 기업 \(companies)곳의 공시를 인터넷 없이 읽을 수 있어요.",
            "Filings from \(companies) companies in Korea and the US, readable offline.")
    }

    /// Word pairs that read as one phrase, so a line never splits them (`쉬운` / `말로`,
    /// `투자` / `조언을`).
    static let phrases = ["쉬운 말로", "투자 조언"]

    /// A title or body ready to wrap: one-letter words and the phrases above stay with the
    /// next word, and the last words stay together. The visible text is unchanged.
    static func wrapping(_ text: String) -> String {
        var text = text.bindingShortWords
        for phrase in phrases {
            text = text.replacingOccurrences(of: phrase, with: phrase.replacingOccurrences(of: " ", with: "\u{00A0}"))
        }
        return AskCopy.keepingTail(text)
    }

    static func skip(_ language: Language) -> String { language("건너뛰기", "Skip") }
    static func next(_ language: Language) -> String { language("다음", "Next") }
    static func start(_ language: Language) -> String { language("시작하기", "Get started") }

    /// `페이지 2/4` / `Page 2 of 4`, for VoiceOver on the page dots.
    static func position(_ index: Int, of count: Int, _ language: Language) -> String {
        language("페이지 \(index + 1)/\(count)", "Page \(index + 1) of \(count)")
    }

    /// The row at the bottom of 용어 / Glossary.
    static func reopenRow(_ language: Language) -> String {
        language("Footnote 안내 다시 보기", "Show the Footnote guide again")
    }

    /// The Help menu item.
    static func helpItem(_ language: Language) -> String { language("Footnote 안내", "Footnote Guide") }
}
