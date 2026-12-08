import FootnoteKit
import SwiftUI

/// 내 회사 / My companies (D137, ADR 0013): one card per followed company, in the order the
/// reader followed them. With none followed it points to 찾기.
struct MyCompaniesView: View {
    @Environment(\.language) private var language
    @Environment(FollowedCompanies.self) private var following
    let store: BundleStore
    let openFind: () -> Void

    /// A card is at least this wide; on a wide window the grid adds columns.
    private static let columns = [GridItem(.adaptive(minimum: 340, maximum: 560), spacing: 12, alignment: .top)]

    var body: some View {
        let cards = CompanyCard.cards(store: store, followed: following.order)
        ScrollView {
            if cards.isEmpty {
                empty
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(words: CardCopy.subtitle(count: cards.count, language))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 4)
                    LazyVGrid(columns: Self.columns, spacing: 12) {
                        ForEach(cards) { card in
                            NavigationLink(value: Route.company(card.id)) {
                                CompanyCardView(card: card, dataAsOf: store.meta.dataAsOf)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("company-\(card.id)")
                        }
                    }
                    SectionNote(text: language("회사를 더 담거나 빼려면 찾기에서 하세요.",
                                               "To add or remove companies, use Find."))
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle(language("내 회사", "My companies"))
        .languageToolbar()
        .accessibilityIdentifier("mine-page")
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(language("아직 담은 회사가 없어요", "No companies yet"), systemImage: "star")
                .accessibilityIdentifier("mine-empty")
        } description: {
            Text(words: language("회사를 담으면 실적을 여기서 한눈에 볼 수 있어요.",
                                 "Add some to see their results here."))
                // The system's secondary grey measured 3.6:1 on Background (#86868B on #F5F6F8).
                .foregroundStyle(Theme.muted)
        } actions: {
            Button(action: openFind) {
                Text(words: language("회사 찾아서 담기", "Find companies to add"))
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(Theme.pine)
            .accessibilityIdentifier("find-companies")
        }
        .padding(.top, 40)
    }
}

/// One company's card: its name, 새 공시 when there is any, then revenue as the large
/// figure and operating income under it, each with its change from the year before in text
/// only. Text wraps and stacks at large sizes; VoiceOver reads the card as one element.
private struct CompanyCardView: View {
    @Environment(\.language) private var language
    let card: CompanyCard
    let dataAsOf: CivilDate

    var body: some View {
        let year = card.yearLabel(dataAsOf: dataAsOf, language)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                CompanyName(company: card.company)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Chevron()
            }
            if card.newFilings > 0 {
                TagView(text: CardCopy.newFilings(card.newFilings, language), kind: .new)
            }
            if let revenue = card.revenue {
                CardFigure(row: revenue, year: year, isLarge: true)
            }
            if let income = card.operatingIncome {
                CardFigure(row: income, year: year, isLarge: false)
            }
            if card.figures == nil {
                Text(words: language("연간 실적이 아직 없어요", "No annual results yet"))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CardCopy.spoken(card, dataAsOf: dataAsOf, language))
        .accessibilityHint(language("회사 페이지를 열어요", "Opens the company page"))
        .accessibilityAddTraits(.isLink)
    }
}

/// A figure on a card: its label, the amount, and the change. The change is text in the ink
/// colour with its ▲ or ▼, never a bar or a colour alone.
private struct CardFigure: View {
    @Environment(\.language) private var language
    let row: AnswerFigureRow
    let year: String?
    let isLarge: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(words: CardCopy.figureLabel(row, year: year, language))
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let current = row.current {
                amount(AskCopy.shortened(current, language))
                if let change = CardCopy.change(row, language) {
                    Text(words: change)
                        .font(isLarge ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(words: AskCopy.notInReport(language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private func amount(_ text: String) -> some View {
        let font: Font = isLarge ? .largeTitle.bold() : .title3.weight(.semibold)
        Group {
            if language == .en {
                Text(words: text).fixedSize(horizontal: false, vertical: true)
            } else {
                UnbrokenNumbers(text: text)
            }
        }
        .font(font)
        .monospacedDigit()
        .foregroundStyle(Theme.ink)
    }
}
