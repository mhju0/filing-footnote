import Foundation

// A filing row's second line and the search across filings and terms (2026-11-26 review,
// issues 3, 13 and 15; D106). The second line is only ever an approved summary line: the
// bundle holds nothing else (`BundleStore` refuses any other review state).

extension BundleStore {
    /// The first line of a filing's approved summary in `language`; nil when it has none, so
    /// the row then shows no second line.
    public func firstSummaryLine(filingID: String, language: Language) -> String? {
        summary(forFiling: filingID, language: language, section: .summary)?.lines.first
    }
}

extension Titles {
    /// The ids of the filings whose title in `language` another filing in `filings` shares
    /// (`기타 경영 사항` twice on one company page).
    public static func repeatedTitleIDs(_ filings: [Filing], language: Language) -> Set<String> {
        let titles = filings.map { ($0.id, title(for: $0, language: language)) }
        var counts: [String: Int] = [:]
        for (_, title) in titles { counts[title, default: 0] += 1 }
        return Set(titles.filter { counts[$0.1, default: 0] > 1 }.map(\.0))
    }
}

/// Search text compared the way the Companies field compares it: case, accents, width,
/// spaces, dots and hyphens ignored.
public enum SearchText {
    public static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { !$0.isWhitespace && $0 != "." && $0 != "-" }
    }

    fileprivate static func words(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "." && $0 != "/" }
            .map { normalized(String($0)) }.filter { !$0.isEmpty }
    }

    /// Use the directory's substring match, including when a name spans several words.
    fileprivate static func topics(in words: [String], companyNames: Set<String>, hasForm: Bool) -> [String]? {
        guard !words.isEmpty, hasForm || words.count > 1 else { return nil }
        var issuerWords = IndexSet()
        for start in words.indices {
            var name = ""
            for end in start..<words.count {
                name += words[end]
                guard companyNames.contains(where: { $0.contains(name) }) else { break }
                issuerWords.insert(integersIn: start..<(end + 1))
            }
        }
        guard !issuerWords.isEmpty, hasForm || issuerWords.count < words.count else { return nil }
        return words.indices.compactMap { issuerWords.contains($0) ? nil : words[$0] }
    }

    /// Whether `text` is a numbered SEC form in search spelling: one to three digits then one
    /// to three letters (`10k`, `8k`, `424b`), or `s`, `f`, `sf`, `n`, `t` or `u` then one to
    /// three digits (`s1`, `f3`), each optionally ending in `/a`. Lowercase ASCII only. It
    /// runs for every word of every search, so it reads the bytes directly; compiling a
    /// regular expression on each call was the slowest part of a search.
    static func isNumberedForm(_ text: String) -> Bool {
        var bytes = Array(text.utf8)
        if bytes.suffix(2).elementsEqual("/a".utf8) { bytes.removeLast(2) }
        let isDigit: (UInt8) -> Bool = { $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }
        let isLetter: (UInt8) -> Bool = { $0 >= UInt8(ascii: "a") && $0 <= UInt8(ascii: "z") }
        let digits = bytes.prefix(while: isDigit)
        if !digits.isEmpty {
            let letters = bytes.dropFirst(digits.count)
            return digits.count <= 3 && (1...3).contains(letters.count) && letters.allSatisfy(isLetter)
        }
        let letters = bytes.prefix(while: isLetter)
        let rest = bytes.dropFirst(letters.count)
        return ["s", "f", "sf", "n", "t", "u"].contains(String(decoding: letters, as: UTF8.self))
            && (1...3).contains(rest.count) && rest.allSatisfy(isDigit)
    }

    /// Numbered SEC forms stay a single term even when the edition has no filing of that type.
    private static func numberedForm(in words: [String], at start: Int) -> (end: Int, form: String)? {
        guard start < words.endIndex else { return nil }
        var end = start
        var form = words[start]
        if !isNumberedForm(form) {
            end += 1
            guard end < words.endIndex else { return nil }
            form += words[end]
            guard isNumberedForm(form) else { return nil }
        }
        let tail = words.dropFirst(end + 1)
        if !form.hasSuffix("/a") {
            if tail.first == "/a" { return (end + 1, form + "/a") }
            if tail.starts(with: ["/", "a"]) { return (end + 2, form + "/a") }
        }
        return (end, form)
    }

    /// Match both numbered forms and complete regulator form names present in the edition.
    fileprivate static func filingQuery(_ words: [String], forms: [String]) -> (words: [String], forms: Set<String>) {
        var result: [String] = []
        var requestedForms: Set<String> = []
        var start = words.startIndex
        while start < words.endIndex {
            let explicit = words[start] == "form" && start + 1 < words.endIndex
            let first = explicit ? start + 1 : start
            var candidate = ""
            var match = numberedForm(in: words, at: first)
            if explicit, match == nil { match = (first, words[first]) }
            for index in first..<words.endIndex {
                candidate += words[index]
                guard forms.contains(where: { $0.hasPrefix(candidate) }) else { break }
                if index >= (match?.end ?? first), forms.contains(candidate) { match = (index, candidate) }
            }
            if let match {
                if explicit || match.form.allSatisfy(\.isASCII) {
                    requestedForms.insert(match.form)
                } else {
                    result.append(match.form)
                }
                start = match.end + 1
            } else {
                result.append(words[start])
                start += 1
            }
        }
        return (result, requestedForms)
    }
}

/// What the Companies search finds besides companies: recent filings whose type or title
/// matches (`배당` finds the dividend decisions), and glossary terms.
public struct DirectoryMatches: Sendable {
    /// At most this many of each kind, so companies stay the first thing the field finds.
    public static let maxFilings = 5
    public static let maxTerms = 5

    /// Recent events and bundled periodic reports, newest first.
    public let filings: [Filing]
    /// How many filings matched, including those not shown.
    public let filingCount: Int
    /// An administrative disclosure found by its exact receipt.
    public let notice: Notice?
    /// In dictionary order for `language`.
    public let terms: [GlossaryEntry]

    public var isEmpty: Bool { filings.isEmpty && notice == nil && terms.isEmpty }
}

struct ReceiptIndex: Sendable {
    let filingReceipts: [String: Int]
    let noticeReceipts: [String: Int]

    init(store: BundleStore) {
        func receipts(_ ids: [String]) -> [String: Int] {
            var result: [String: Int] = [:]
            for (index, id) in ids.enumerated() {
                let normalized = SearchText.normalized(id)
                let receipt = normalized.split(separator: ":").last.map(String.init) ?? normalized
                for key in [normalized, receipt] where result[key] == nil {
                    result[key] = index
                }
            }
            return result
        }
        filingReceipts = receipts(store.filings.map(\.id))
        noticeReceipts = receipts(store.notices.map(\.id))
    }
}

struct DirectoryIndex: Sendable {
    struct Entry: Sendable {
        let filing: Filing
        let form: String
        let titles: [String]
    }

    let entries: [Entry]
    let forms: [String]
    let aliases: [(String, Set<String>)]

    init(store: BundleStore) {
        forms = Set(store.filings.map(\.form)).flatMap { raw -> [String] in
            let form = SearchText.normalized(raw)
            return [form, String(form.prefix { $0 != "/" })]
        }
        aliases = store.companies.map { company in
            let names = [company.nameKo, company.nameEn, Titles.name(of: company, language: .en), company.ticker]
            return (company.id, Set(names.map { SearchText.words($0).joined() }))
        }
        let candidates = store.newsFeed.allFilings + store.filings.filter { $0.kind != .event }
        // Many rows share a form, category or translated title. Discard the lookup after construction.
        var normalized: [String: String] = [:]
        func titleKey(_ text: String) -> String {
            if let key = normalized[text] { return key }
            let key = SearchText.words(text).joined()
            normalized[text] = key
            return key
        }
        entries = candidates.sorted { $0.filedOn > $1.filedOn }.map { filing in
            let titles = Language.allCases.flatMap { lang in
                [filing.category.label(lang), Titles.title(for: filing, language: lang)]
            } + [filing.form, filing.titleOriginal, filing.periodLabel ?? ""]
            return Entry(filing: filing, form: SearchText.normalized(filing.form),
                         titles: Array(Set(titles.map(titleKey))).filter { !$0.isEmpty })
        }
    }
}

extension BundleStore {
    /// Filings and terms that match `query` in either language. An empty query matches
    /// nothing.
    public func directoryMatches(_ query: String, language: Language) -> DirectoryMatches {
        let needle = SearchText.normalized(query)
        guard !needle.isEmpty else { return DirectoryMatches(filings: [], filingCount: 0, notice: nil, terms: []) }
        if needle.first?.isNumber == true || needle.hasPrefix("dart:") || needle.hasPrefix("sec:") {
            let receipts = indexes.receipts.withLock { cached in
                if let cached { return cached }
                let built = ReceiptIndex(store: self)
                cached = built
                return built
            }
            if let i = receipts.filingReceipts[needle] {
                return DirectoryMatches(filings: [filings[i]], filingCount: 1, notice: nil, terms: [])
            }
            if let i = receipts.noticeReceipts[needle] {
                return DirectoryMatches(filings: [], filingCount: 0, notice: notices[i], terms: [])
            }
        }
        let index = indexes.directory.withLock { cached in
            if let cached { return cached }
            let built = DirectoryIndex(store: self)
            cached = built
            return built
        }
        let tokens = SearchText.words(query)
        let terms = Array(sortedGlossary(language: language, matching: query).prefix(DirectoryMatches.maxTerms))
        guard !tokens.isEmpty else { return DirectoryMatches(filings: [], filingCount: 0, notice: nil, terms: terms) }
        let search = SearchText.filingQuery(tokens, forms: index.forms)
        let hasForm = !search.forms.isEmpty
        let titleQueries = Set([tokens.joined(), search.words.joined()]).filter { !$0.isEmpty }
        let topicsByCompany = Dictionary(uniqueKeysWithValues: index.aliases.compactMap { id, names in
            SearchText.topics(in: search.words, companyNames: names, hasForm: hasForm).map { (id, $0) }
        })
        let matched = index.entries.filter { entry in
            if hasForm {
                guard search.forms.allSatisfy({ entry.form == $0 || entry.form == $0 + "/a" }) else { return false }
                if search.words.isEmpty { return true }
            }
            let titles = entry.titles
            if titleQueries.contains(where: { query in titles.contains { $0.contains(query) } }) { return true }
            guard let topics = topicsByCompany[entry.filing.companyID] else { return false }
            return topics.allSatisfy { word in
                titles.contains { $0.contains(word) }
            }
        }
        return DirectoryMatches(
            filings: matched.prefix(DirectoryMatches.maxFilings).map(\.filing), filingCount: matched.count, notice: nil,
            terms: terms)
    }
}
