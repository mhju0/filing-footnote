import FootnoteKit
import SwiftUI

/// 내 회사 / My companies (ADR 0013): the companies the reader follows, newest filing first.
/// Later work turns the rows into cards; with none followed it points to 찾기.
struct MyCompaniesView: View {
    @Environment(\.language) private var language
    @Environment(FollowedCompanies.self) private var following
    let store: BundleStore
    let openFind: () -> Void

    private var companies: [Company] {
        let followed = store.companies.filter { following.ids.contains($0.id) }
        let dates = Dictionary(uniqueKeysWithValues: followed.map { ($0.id, store.latestFiling(companyID: $0.id)?.filedOn) })
        return followed.sorted { lhs, rhs in
            switch (dates[lhs.id] ?? nil, dates[rhs.id] ?? nil) {
            case (let left?, let right?) where left != right: return left > right
            case (_?, nil): return true
            case (nil, _?): return false
            default: return CompanySort.namePrecedes(lhs, rhs, language: language)
            }
        }
    }

    var body: some View {
        let followed = companies
        List {
            if followed.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(language("아직 담은 회사가 없어요", "No companies yet"), systemImage: "star")
                            .accessibilityIdentifier("mine-empty")
                    } description: {
                        Text(words: language("회사를 담으면 실적을 여기서 한눈에 볼 수 있어요.",
                                             "Add some to see their results here."))
                    } actions: {
                        Button(action: openFind) {
                            Text(words: language("회사 찾아서 담기", "Find companies to add"))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .tint(Theme.pine)
                        .accessibilityIdentifier("find-companies")
                    }
                    .listRowBackground(Theme.surface)
                }
            } else {
                Section {
                    ForEach(followed) { company in
                        NavigationLink(value: Route.company(company.id)) {
                            CompanyRow(company: company, latest: store.latestFiling(companyID: company.id),
                                       revenue: RowRevenueChange(store: store, companyID: company.id))
                        }
                        .listRowBackground(Theme.surface)
                        .accessibilityIdentifier("company-\(company.id)")
                    }
                } footer: {
                    SectionNote(text: language("회사를 더 담거나 빼려면 찾기에서 하세요.",
                                               "To add or remove companies, use Find."))
                }
            }
        }
        .groupedScreen()
        .navigationTitle(language("내 회사", "My companies"))
        .languageToolbar()
        .accessibilityIdentifier("mine-page")
    }
}
