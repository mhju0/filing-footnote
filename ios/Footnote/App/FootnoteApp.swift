import FootnoteKit
import SwiftUI

@main
struct FootnoteApp: App {
    private let library = Library.loadBundled()
    @State private var guide: GuideModel
    @State private var about = AboutModel()
    @State private var following = FollowedCompanies.forApp()

    init() {
        LanguageSeed.seed(.standard, preferred: Locale.preferredLanguages)
        _guide = State(initialValue: GuideModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView(library: library, guide: guide, about: about)
                .environment(following)
                #if DEBUG && os(iOS)
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-FootnoteDarkAppearance") ? .dark : nil)
                #endif
        }
        .commands { GuideCommands(guide: guide, about: about) }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        #endif
    }
}

/// The app's language on the very first launch (D124): Korean on a device whose first
/// preferred language is Korean, English on any other. Once `language` holds a value (the
/// globe button saved one, or a `-language` launch argument sets it), the device language is
/// never read again.
enum LanguageSeed {
    static let key = "language"

    static func seed(_ defaults: UserDefaults, preferred: [String]) {
        guard defaults.object(forKey: key) == nil else { return }
        defaults.set(language(preferred: preferred).rawValue, forKey: key)
    }

    static func language(preferred: [String]) -> Language {
        preferred.first.map { $0.lowercased().hasPrefix("ko") } == true ? .ko : .en
    }
}

/// Help ▸ 처음 안내 / Welcome reopens the welcome page, in
/// place of the system's empty Help item. The app menu's About item opens the About screen
/// (D130) in place of the system's standard About panel.
struct GuideCommands: Commands {
    let guide: GuideModel
    let about: AboutModel
    @AppStorage("language") private var stored = Language.ko.rawValue

    private var language: Language { Language(rawValue: stored) ?? .ko }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(AboutCopy.openRow(language)) { about.open() }
        }
        CommandGroup(replacing: .help) {
            Button(GuideCopy.helpItem(language)) { guide.reopen() }
        }
    }
}

/// The bundled data file, opened once at launch.
enum Library: Sendable {
    case ready(BundleStore, FactLabels)
    case failed(BundleError)

    /// Opens `footnote.sqlite` from the app bundle. Debug builds accept a development bundle;
    /// release builds refuse one, so a build with unapproved summaries cannot ship by accident.
    static func loadBundled() -> Library {
        let arguments = ProcessInfo.processInfo.arguments
        let requireRelease = requiresRelease(isDebugBuild: isDebugBuild, arguments: arguments)
        #if DEBUG
        // UI tests open the FootnoteKit fixture: `-FootnoteBundle <absolute path>`.
        if let index = arguments.firstIndex(of: "-FootnoteBundle"), index + 1 < arguments.count {
            return load(url: URL(fileURLWithPath: arguments[index + 1]), labels: FactLabels.bundled,
                        requireRelease: requireRelease)
        }
        #endif
        guard let url = Bundle.main.url(forResource: "footnote", withExtension: "sqlite") else {
            return .failed(.cannotOpen(path: "footnote.sqlite", message: "missing from the app bundle"))
        }
        return load(url: url, labels: FactLabels.bundled, requireRelease: requireRelease)
    }

    /// False in the Release configuration. Unit tests build Debug, so they test
    /// `requiresRelease(isDebugBuild: false, …)` rather than this constant.
    static let isDebugBuild: Bool = {
        #if DEBUG
        true
        #else
        false
        #endif
    }()

    /// Whether this launch refuses a development bundle: always in a release build; in a
    /// debug build only with `-FootnoteRequireRelease`.
    static func requiresRelease(isDebugBuild: Bool, arguments: [String]) -> Bool {
        !isDebugBuild || arguments.contains("-FootnoteRequireRelease")
    }

    /// True only in a build made with `FOOTNOTE_CHANNEL=testflight` (ios/scripts/testflight.sh):
    /// the one channel whose release gate accepts a preview bundle (D90).
    static let allowsPreview: Bool = {
        #if FOOTNOTE_CHANNEL_testflight
        true
        #else
        false
        #endif
    }()

    static func load(
        url: URL, labels: FactLabels, requireRelease: Bool, allowingPreview: Bool = allowsPreview
    ) -> Library {
        do {
            let store = try BundleStore(contentsOf: url)
            if requireRelease { try store.requireRelease(allowingPreview: allowingPreview) }
            return .ready(store, labels)
        } catch {
            return .failed(error)
        }
    }
}
