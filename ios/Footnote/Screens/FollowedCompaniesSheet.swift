import FootnoteKit
import SwiftUI

struct FollowedCompaniesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.language) private var language
    @Environment(FollowedCompanies.self) private var following
    let companies: [Company]

    var body: some View {
        NavigationStack {
            List {
                ForEach([Regulator.dart, .sec], id: \.self) { market in
                    let members = companies.filter { $0.regulator == market }
                    if !members.isEmpty {
                        Section {
                            ForEach(members) { company in
                                companyButton(company)
                            }
                        } header: {
                            SectionTitle(market == .dart ? language("한국", "Korea") : language("미국", "US"))
                        }
                    }
                }
            }
            .groupedScreen()
            .navigationTitle(language("관심 기업", "Followed companies"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language("완료", "Done")) { dismiss() }
                        .accessibilityIdentifier("following-done")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 440)
        #endif
    }

    private func companyButton(_ company: Company) -> some View {
        let selected = following.ids.contains(company.id)
        return Button { following.toggle(company.id) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(words: Titles.name(of: company, language: language))
                        .foregroundStyle(Theme.ink)
                    Text(verbatim: company.ticker)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.pine : Theme.muted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Theme.minTarget)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.surface)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("follow-choice-\(company.id)")
    }
}
