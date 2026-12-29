import Foundation

/// Which companies the 공시 tab lists (D137): the ones the reader follows, or all of them.
public enum FilingScope: Sendable, Hashable {
    case followed, all

    /// The reader's pick, or the default: followed companies when any are followed, else all.
    /// With none followed the list is always every company, as in the prototype.
    public static func effective(chosen: FilingScope?, followedCount: Int) -> FilingScope {
        guard followedCount > 0 else { return .all }
        return chosen ?? .followed
    }
}

/// The 공시 tab's list: every filing of the scoped companies, reports included, narrowed by
/// one kind group, cut to a page of rows and grouped by day, then by company (D137).
public struct FilingFeed: Sendable {
    /// Rows shown first, and added by each 「더 보기」.
    public static let pageSize = 40

    public let dataAsOf: CivilDate
    /// The kind group applied. A group with no filing in the scope is dropped to nil, so a
    /// scope change never strands the reader on an empty list.
    public let group: FilingGroup?
    /// Chip counts for the scope, before the kind group is applied.
    public let counts: FilingGroupCounts
    /// Every filing that matches the scope and the group, newest first.
    public let matches: [Filing]
    public let days: [DaySection]
    public let shownCount: Int

    public var remaining: Int { matches.count - shownCount }
    public var isEmpty: Bool { matches.isEmpty }

    /// The filing beside the list: the chosen one while the list has it, also below the rows
    /// shown so far, and the first one otherwise.
    public func detail(chosen id: String?) -> String? {
        (matches.first { $0.id == id } ?? matches.first)?.id
    }

    /// `filings` newest first. `limit` is the number of rows to show; it is at least one page.
    public init(filings: [Filing], dataAsOf: CivilDate, group: FilingGroup?, limit: Int = Self.pageSize) {
        self.dataAsOf = dataAsOf
        let counts = FilingGroupCounts(filings)
        self.counts = counts
        let applied = group.flatMap { counts.count(for: $0) > 0 ? $0 : nil }
        self.group = applied
        matches = applied.map { kind in filings.filter { $0.group == kind } } ?? filings
        shownCount = min(matches.count, max(limit, Self.pageSize))
        days = NewsSections.group(Array(matches.prefix(shownCount)), dataAsOf: dataAsOf)
    }

    public init(store: BundleStore, scope: FilingScope, followed: Set<String>, group: FilingGroup?,
                limit: Int = Self.pageSize) {
        self.init(
            filings: Self.pool(store: store, scope: scope, followed: followed), dataAsOf: store.meta.dataAsOf,
            group: group, limit: limit)
    }

    /// The rows one more 「더 보기」 adds.
    public var nextPage: Int { min(Self.pageSize, remaining) }

    /// Every filing of the scoped companies, newest first; on one day, companies in list
    /// order, then the filing id.
    public static func pool(store: BundleStore, scope: FilingScope, followed: Set<String>) -> [Filing] {
        let all = store.indexes.orderedFeed.withLock { cached in
            if let cached { return cached }
            let order = Dictionary(uniqueKeysWithValues: store.companies.map { ($0.id, $0.sortOrder) })
            let sorted = store.filings
                .filter { order[$0.companyID] != nil }
                .sorted {
                    if $0.filedOn != $1.filedOn { return $0.filedOn > $1.filedOn }
                    let left = order[$0.companyID] ?? .max, right = order[$1.companyID] ?? .max
                    if left != right { return left < right }
                    return $0.id > $1.id
                }
            cached = sorted
            return sorted
        }
        return scope == .all ? all : all.filter { followed.contains($0.companyID) }
    }
}
