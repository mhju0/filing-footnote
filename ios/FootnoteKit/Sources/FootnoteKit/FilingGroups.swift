import Foundation

/// The six filing-kind groups of the filter chips in 공시 (D137, simple5 `TYPES`). Every
/// `FilingCategory` belongs to exactly one group; an unknown category falls into `.other`.
public enum FilingGroup: String, CaseIterable, Sendable, Hashable, Identifiable {
    case results, reports, holders, people, money, other

    public var id: String { rawValue }

    /// The categories listed under the group, in prototype order.
    public var categories: [FilingCategory] {
        switch self {
        case .results: [.earnings, .unitSales, .outlook]
        case .reports: [.annual, .quarterly]
        case .holders: [.dividend, .buyback, .shareholderValue]
        case .people: [.leadership, .meeting, .management]
        case .money: [.capital, .deal, .lending]
        case .other: [.clarification, .operations, .legal]
        }
    }

    public func label(_ language: Language) -> String {
        let (ko, en): (String, String) = switch self {
        case .results: ("실적", "Results")
        case .reports: ("정기 보고서", "Reports")
        case .holders: ("배당·자사주", "Payouts")
        case .people: ("경영진·주총", "People")
        case .money: ("자금·거래", "Deals")
        case .other: ("해명·사고·소송", "Legal & other")
        }
        return language == .ko ? ko : en
    }

    public init(category: FilingCategory) {
        self = Self.allCases.first { $0.categories.contains(category) } ?? .other
    }

    /// The group for a raw category key from outside the enum; unknown keys are `.other`.
    public init(categoryKey: String) {
        self = FilingCategory(rawValue: categoryKey).map(FilingGroup.init(category:)) ?? .other
    }
}

extension Filing {
    public var group: FilingGroup { FilingGroup(category: category) }
}

/// Counts for the filter chips: the whole list, then each group with at least one filing,
/// in group order, so a chip never leads to an empty list.
public struct FilingGroupCounts: Sendable, Hashable {
    public let all: Int
    public let groups: [(group: FilingGroup, count: Int)]

    public init(_ filings: [Filing]) {
        all = filings.count
        var counts: [FilingGroup: Int] = [:]
        for filing in filings { counts[filing.group, default: 0] += 1 }
        groups = FilingGroup.allCases.compactMap { group in
            counts[group].map { (group, $0) }
        }
    }

    public func count(for group: FilingGroup) -> Int { groups.first { $0.group == group }?.count ?? 0 }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.all == rhs.all && lhs.groups.map(\.group) == rhs.groups.map(\.group)
            && lhs.groups.map(\.count) == rhs.groups.map(\.count)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(all)
        for entry in groups { hasher.combine(entry.group); hasher.combine(entry.count) }
    }
}

/// The heading above one day: the date, its weekday, and 오늘 / 어제 when it applies
/// (simple5 `dayHead`). The view formats the words; this holds the facts.
public struct DayHeading: Sendable, Hashable {
    public enum Relative: Sendable, Hashable { case today, yesterday }

    public let date: CivilDate
    /// 0 is Sunday, as in the prototype.
    public let weekday: Int
    public let relative: Relative?

    public init(date: CivilDate, dataAsOf: CivilDate) {
        self.date = date
        weekday = ((date.dayNumber + 4) % 7 + 7) % 7  // 1970-01-01 was a Thursday.
        switch date.days(to: dataAsOf) {
        case 0: relative = .today
        case 1: relative = .yesterday
        default: relative = nil
        }
    }

    /// `11월 18일 수요일 · 오늘` / `Nov 18 Wed · today`.
    public func text(_ language: Language) -> String {
        let ko = ["일", "월", "화", "수", "목", "금", "토"], en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let tail: String
        switch (relative, language) {
        case (nil, _): tail = ""
        case (.today?, .ko): tail = " · 오늘"
        case (.yesterday?, .ko): tail = " · 어제"
        case (.today?, .en): tail = " · today"
        case (.yesterday?, .en): tail = " · yesterday"
        }
        return language == .ko
            ? "\(date.month)월 \(date.day)일 \(ko[weekday])요일\(tail)"
            : "\(months[date.month - 1]) \(date.day) \(en[weekday])\(tail)"
    }
}

/// One company's filings within a day, newest first as given.
public struct CompanyFilings: Sendable, Hashable, Identifiable {
    public let companyID: String
    public let filings: [Filing]
    public var id: String { companyID }
}

/// One day of the list in 공시: its heading and the companies that filed, in order of first
/// appearance, so a company name never repeats within a day.
public struct DaySection: Sendable, Hashable, Identifiable {
    public let heading: DayHeading
    public let companies: [CompanyFilings]
    public var id: String { heading.date.iso }
}

public enum NewsSections {
    /// Groups a newest-first filing list into days, and each day into company groups.
    public static func group(_ filings: [Filing], dataAsOf: CivilDate) -> [DaySection] {
        FilingDay.group(filings).map { day in
            var order: [String] = []
            var byCompany: [String: [Filing]] = [:]
            for filing in day.filings {
                if byCompany[filing.companyID] == nil { order.append(filing.companyID) }
                byCompany[filing.companyID, default: []].append(filing)
            }
            return DaySection(
                heading: DayHeading(date: day.date, dataAsOf: dataAsOf),
                companies: order.map { CompanyFilings(companyID: $0, filings: byCompany[$0] ?? []) })
        }
    }

    /// 새 공시 per company: event filings within seven days of the data date, by the same
    /// `Freshness` rule as the rows. Companies with none are absent.
    public static func newCounts(_ filings: [Filing], dataAsOf: CivilDate) -> [String: Int] {
        var counts: [String: Int] = [:]
        for filing in filings where Freshness.isNew(filing, dataAsOf: dataAsOf) {
            counts[filing.companyID, default: 0] += 1
        }
        return counts
    }
}
