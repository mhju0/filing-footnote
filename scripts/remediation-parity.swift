import Foundation

// Run the same queries against the two compiled revisions and compare the output byte for byte.
for path in CommandLine.arguments.dropFirst() {
    let store = try BundleStore(contentsOf: URL(fileURLWithPath: path))
    let followed = Set(store.companies.prefix(3).map(\.id))
    for scope in [FilingScope.all, .followed] {
        print(FilingFeed.pool(store: store, scope: scope, followed: followed).map(\.id))
    }
    print(store.newsFeed.allFilings.map(\.id))
    for company in store.companies {
        guard let page = CompanyPage(store: store, companyID: company.id) else { fatalError(company.id) }
        print(company.id, page.filings.map(\.id), page.earlierFilings.map(\.id),
              page.notices.map(\.id), page.earlierNotices.map(\.id))
    }
    var queries = ["apple", "10-k", "9999999999999", "삼성", "배당", "Form 8 K / A",
                   "Samsung dividend", "AAPL 10-K", "사업보고서", "주주", "EPS", "매출액", " "]
    queries += store.filings.prefix(3).map(\.id)
    queries += store.notices.prefix(3).map(\.id)
    for query in queries {
        for language in Language.allCases {
            let result = store.directoryMatches(query, language: language)
            print(query, language, result.filingCount, result.filings.map(\.id), result.notice?.id ?? "",
                  result.terms.map(\.termKey))
        }
    }
}
