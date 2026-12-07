import FootnoteKit
import SwiftUI

/// Whether the welcome page shows (D137): once, on the very first launch. Finishing or
/// closing it marks it seen (`guideSeen`); quitting mid-way does not, so it shows again on
/// the next launch. It reopens from About and from the Help menu.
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

/// Debug launch arguments for the welcome page. Release builds ignore them.
/// - `-FootnoteSkipGuideAndTips`: no welcome page on this launch (UI tests and the
///   screenshot script). It is not marked seen.
/// - `-FootnoteResetGuide`: forgets that the welcome page was seen, so it shows on this launch.
struct GuideLaunch: Sendable {
    var skipsGuideAndTips = false
    var resetsGuide = false

    init(arguments: [String], isDebugBuild: Bool) {
        guard isDebugBuild else { return }
        skipsGuideAndTips = arguments.contains("-FootnoteSkipGuideAndTips")
        resetsGuide = arguments.contains("-FootnoteResetGuide")
    }

    static let current = GuideLaunch(
        arguments: ProcessInfo.processInfo.arguments, isDebugBuild: Library.isDebugBuild)
}

/// The labels that bring the welcome page back: the row at the end of About and the Help
/// menu item.
enum GuideCopy {
    static func reopenRow(_ language: Language) -> String {
        language("처음 안내 다시 보기", "Show the welcome again")
    }

    static func helpItem(_ language: Language) -> String { language("처음 안내", "Welcome") }
}
