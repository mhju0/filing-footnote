import Foundation
import FootnoteKit
import Testing
@testable import Footnote

/// The welcome page's seen flag and its launch arguments (D104, D137).
@MainActor
@Suite("First-run welcome")
struct GuideTests {
    /// A private defaults domain per test, removed afterwards.
    private final class Defaults {
        let name = "guide-tests-\(UUID().uuidString)"
        lazy var store = UserDefaults(suiteName: name)!
        deinit { UserDefaults().removePersistentDomain(forName: name) }
    }

    private static let plain = GuideLaunch(arguments: [], isDebugBuild: true)

    @Test func showsOnFirstLaunchOnly() {
        let defaults = Defaults()
        let first = GuideModel(defaults: defaults.store, launch: Self.plain)
        #expect(first.isPresented)
        #expect(!first.hasBeenSeen)

        first.finish()
        #expect(!first.isPresented)
        #expect(first.hasBeenSeen)

        let second = GuideModel(defaults: defaults.store, launch: Self.plain)
        #expect(!second.isPresented)
    }

    /// Quitting mid-way marks nothing, so the guide shows again on the next launch.
    @Test func showsAgainWhenNotFinished() {
        let defaults = Defaults()
        _ = GuideModel(defaults: defaults.store, launch: Self.plain)
        #expect(GuideModel(defaults: defaults.store, launch: Self.plain).isPresented)
    }

    /// Starting and skipping both call `finish`; closing the sheet does too.
    @Test func finishingTwiceIsHarmless() {
        let defaults = Defaults()
        let guide = GuideModel(defaults: defaults.store, launch: Self.plain)
        guide.finish()
        guide.finish()
        #expect(!guide.isPresented)
        #expect(guide.hasBeenSeen)
    }

    @Test func reopensAfterBeingSeen() {
        let defaults = Defaults()
        let guide = GuideModel(defaults: defaults.store, launch: Self.plain)
        guide.finish()
        guide.reopen()
        #expect(guide.isPresented)
        guide.finish()
        #expect(!guide.isPresented)
        #expect(!GuideModel(defaults: defaults.store, launch: Self.plain).isPresented)
    }

    /// The test argument hides the guide for one launch without marking it seen.
    @Test func skipArgumentHidesWithoutMarkingSeen() {
        let defaults = Defaults()
        let skip = GuideLaunch(arguments: ["-FootnoteSkipGuideAndTips"], isDebugBuild: true)
        let guide = GuideModel(defaults: defaults.store, launch: skip)
        #expect(!guide.isPresented)
        #expect(!guide.hasBeenSeen)
        #expect(GuideModel(defaults: defaults.store, launch: Self.plain).isPresented)
    }

    @Test func resetArgumentShowsASeenGuide() {
        let defaults = Defaults()
        GuideModel(defaults: defaults.store, launch: Self.plain).finish()
        let reset = GuideLaunch(arguments: ["-FootnoteResetGuide"], isDebugBuild: true)
        #expect(GuideModel(defaults: defaults.store, launch: reset).isPresented)
    }

    @Test func launchArguments() {
        let all = GuideLaunch(
            arguments: ["-FootnoteSkipGuideAndTips", "-FootnoteResetGuide"], isDebugBuild: true)
        #expect(all.skipsGuideAndTips && all.resetsGuide)
    }

    /// A release build ignores every test argument: the welcome page shows on first launch.
    @Test func releaseBuildIgnoresTheArguments() {
        let release = GuideLaunch(arguments: ["-FootnoteSkipGuideAndTips"], isDebugBuild: false)
        #expect(!release.skipsGuideAndTips)
        let defaults = Defaults()
        #expect(GuideModel(defaults: defaults.store, launch: release).isPresented)
    }

    /// D124: the first launch follows the device's first preferred language, Korean for
    /// any Korean locale and English otherwise; a language already saved is kept.
    @Test func firstLaunchLanguageFollowsTheDevice() {
        #expect(LanguageSeed.language(preferred: ["ko-KR", "en-US"]) == .ko)
        #expect(LanguageSeed.language(preferred: ["ko"]) == .ko)
        #expect(LanguageSeed.language(preferred: ["en-KR", "ko-KR"]) == .en)
        #expect(LanguageSeed.language(preferred: ["ja-JP"]) == .en)
        #expect(LanguageSeed.language(preferred: []) == .en)

        let english = Defaults()
        LanguageSeed.seed(english.store, preferred: ["en-US"])
        #expect(english.store.string(forKey: LanguageSeed.key) == "en")

        let korean = Defaults()
        LanguageSeed.seed(korean.store, preferred: ["ko-KR"])
        #expect(korean.store.string(forKey: LanguageSeed.key) == "ko")

        // A saved choice wins over the device on every later launch.
        let chosen = Defaults()
        chosen.store.set("ko", forKey: LanguageSeed.key)
        LanguageSeed.seed(chosen.store, preferred: ["en-US"])
        #expect(chosen.store.string(forKey: LanguageSeed.key) == "ko")
    }
}
