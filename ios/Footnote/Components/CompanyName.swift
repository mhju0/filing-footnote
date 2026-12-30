import FootnoteKit
import SwiftUI

extension Company {
    /// Where the company files: `한국 · DART`, `미국 · SEC` (`Korea · DART`, `US · SEC`).
    func origin(_ language: Language) -> String {
        switch regulator {
        case .dart: language("한국 · DART", "Korea · DART")
        case .sec: language("미국 · SEC", "US · SEC")
        }
    }

    /// The name, then where it files, as VoiceOver reads them: `삼성전자, 한국 · DART`.
    func spokenName(_ language: Language) -> String {
        Titles.name(of: self, language: language) + ", " + origin(language)
    }

    /// The ticker and, when the regulator gives one, the market: `005930 · KOSPI`.
    var tickerLine: String {
        [ticker, market].compactMap { $0 }.joined(separator: Copy.dot)
    }
}

/// A company is named one way everywhere: its name in bold Pine ink, then an outlined tag
/// saying where it files. Pine itself stays for things the reader can press. `.large` is
/// the company page's title and adds a 3 pt Pine underline under the name. VoiceOver reads
/// the name, then the origin.
struct CompanyName: View {
    enum Size { case regular, large }

    @Environment(\.language) private var language
    let company: Company
    var size = Size.regular
    /// On a selected row's tint the name takes the primary colour, as the row's other text.
    var onFill = false

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 4) {
            name
            OriginTag(company: company)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(company.spokenName(language))
    }

    @ViewBuilder private var name: some View {
        let text = Text(words: Titles.name(of: company, language: language))
            .font(size == .large ? .largeTitle.bold() : .body.bold())
            .foregroundStyle(onFill ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.companyInk))
            .fixedSize(horizontal: false, vertical: true)
        if size == .large {
            text
                .padding(.bottom, 6)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Theme.pine).frame(height: 3)
                }
        } else {
            text
        }
    }
}

/// The outlined `한국 · DART` / `미국 · SEC` tag.
struct OriginTag: View {
    @Environment(\.language) private var language
    let company: Company

    var body: some View {
        Text(words: company.origin(language))
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.muted)
            // `US · SEC` never breaks in two: where the row is too narrow, its text shrinks.
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.muted, lineWidth: 1))
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
    }
}

/// The box near the top of a filing page: who filed it, where it files and its ticker. A
/// Pine 4 pt edge leads it; a tap opens the company page.
struct FiledByBox: View {
    @Environment(\.language) private var language
    @Environment(\.navigate) private var navigate
    let company: Company

    var body: some View {
        Button { navigate(.company(company.id)) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(words: language("공시한 회사", "Filed by"))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    CompanyName(company: company)
                    Text(verbatim: company.tickerLine)
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Chevron()
            }
            .padding(.vertical, 10)
            .padding(.trailing, 16)
            .padding(.leading, 20)
            .frame(maxWidth: .infinity, minHeight: Theme.minTarget, alignment: .leading)
            .background(Theme.surface)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.pine).frame(width: 4) }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardCorner, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(language("공시한 회사", "Filed by") + ": " + company.spokenName(language))
        .accessibilityValue(company.tickerLine)
        .accessibilityHint(language("회사 페이지를 열어요", "Opens the company page"))
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("filed-by")
        .listRowBackground(Color.clear)
        // 16 above keeps the box clear of the row's own corners, as in `buttonRow`.
        .listRowInsets(EdgeInsets(top: 16, leading: 0, bottom: 10, trailing: 0))
        .listRowSeparator(.hidden)
    }
}
