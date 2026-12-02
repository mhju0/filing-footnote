import Foundation
import Observation

@MainActor @Observable
final class FollowedCompanies {
    private let defaults: UserDefaults
    private static let key = "followedCompanyIDs"
    private(set) var ids: Set<String>
    var newsFollowingOnly: Bool {
        didSet { defaults.set(newsFollowingOnly, forKey: "newsFollowingOnly") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ids = Set(defaults.stringArray(forKey: Self.key) ?? [])
        newsFollowingOnly = defaults.bool(forKey: "newsFollowingOnly")
    }

    static func forApp() -> FollowedCompanies {
        #if DEBUG
        if let suite = ProcessInfo.processInfo.environment["FOOTNOTE_READER_TEST_SUITE"],
           let isolated = UserDefaults(suiteName: suite) { return FollowedCompanies(defaults: isolated) }
        #endif
        return FollowedCompanies()
    }

    func toggle(_ id: String) {
        if !ids.insert(id).inserted { ids.remove(id) }
        defaults.set(ids.sorted(), forKey: Self.key)
    }
}
