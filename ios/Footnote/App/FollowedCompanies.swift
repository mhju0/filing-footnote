import Foundation
import Observation

@MainActor @Observable
final class FollowedCompanies {
    private let defaults: UserDefaults
    private static let key = "followedCompanyIDs"
    /// In the order the reader followed them; 내 회사 shows its cards in this order.
    private(set) var order: [String]
    var ids: Set<String> { Set(order) }
    var newsFollowingOnly: Bool {
        didSet { defaults.set(newsFollowingOnly, forKey: "newsFollowingOnly") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var seen = Set<String>()
        order = (defaults.stringArray(forKey: Self.key) ?? []).filter { seen.insert($0).inserted }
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
        if let index = order.firstIndex(of: id) { order.remove(at: index) } else { order.append(id) }
        defaults.set(order, forKey: Self.key)
    }
}
