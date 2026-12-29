import FootnoteKit
import SwiftUI

/// The About screen's presentation (D130, UX-05). It opens as a sheet from the end of 찾기 and
/// of the glossary, from the link under every summary and, on the Mac, from the app menu.
/// "Show the welcome again" closes it first, then opens the welcome once the sheet is gone.
@MainActor @Observable final class AboutModel {
    var isPresented: Bool
    @ObservationIgnored private var opensGuide = false

    init(launch: LaunchRoute? = .current) {
        isPresented = launch?.kind == .about
    }

    func open() { isPresented = true }

    /// Closes the screen and asks for the welcome once it is closed.
    func showGuide() {
        opensGuide = true
        isPresented = false
    }

    /// Whether the welcome should open now that the sheet is closed; asks once.
    func takeGuideRequest() -> Bool {
        defer { opensGuide = false }
        return opensGuide
    }
}

/// The About screen's copy, approved by the owner on 2026-11-30 (D130). No digit appears in
/// the fixed text; the date and the version come from the bundle and the app.
enum AboutCopy {
    static func title(_ language: Language) -> String { language("앱 정보", "About") }
    static func close(_ language: Language) -> String { language("닫기", "Done") }
    /// The last row of the glossary and the Mac app menu item.
    static func openRow(_ language: Language) -> String { language("Footnote 앱 정보", "About Footnote") }

    static func tagline(_ language: Language) -> String {
        language(
            "한국과 미국 기업이 낸 공시를 쉬운 말로 정리해요.",
            "Company filings from Korea and the US, in plain words.")
    }

    // MARK: - How a summary is made

    static func processHeading(_ language: Language) -> String {
        language("요약을 만드는 과정", "How a summary is made")
    }

    struct Step: Sendable {
        let symbol: String
        let ko: (title: String, body: String)
        let en: (title: String, body: String)

        func title(_ language: Language) -> String { language(ko.title, en.title) }
        func body(_ language: Language) -> String { language(ko.body, en.body) }
    }

    /// The four steps, in the order a line goes through them.
    static let steps: [Step] = [
        Step(
            symbol: "pencil.line",
            ko: ("모델이 초안을 써요",
                 "언어 모델이 공시를 읽고 쉬운 말로 문장을 써요. 일부 공시는 정해진 문장에 공시\u{00A0}표의\u{00A0}값을 넣어 써요."),
            en: ("A model drafts",
                 "A language model reads the filing and drafts plain sentences. Some filings get a fixed sentence filled in from the filing's table.")),
        Step(
            symbol: "checklist",
            ko: ("규칙으로 검사해요",
                 "금액·비율·기간처럼 값을 나타내는 숫자, 판단하는 말, 예측이나 조언이 있거나 회사의 말로 밝히지 않은 문장은 걸러요."),
            en: ("Rules check each line",
                 "A line with an amount, percentage or period in digits, judgement words, a prediction or advice, or one not attributed to the company, is rejected.")),
        Step(
            symbol: "text.quote",
            ko: ("원문과 맞춰 봐요",
                 "문장마다 근거가 된 공시 문장을 찾아 함께 담아요. 요약 아래에서 열어 볼 수 있어요."),
            en: ("Matched to the source",
                 "Each line is matched to the filing's own sentences it rests on. You can open them under the summary.")),
        Step(
            symbol: "checkmark.seal",
            ko: ("운영자가 승인해요",
                 "운영자가 읽고 승인한 문장만 앱에 담겨요."),
            en: ("The owner approves",
                 "Only lines the owner has read and approved ship in the app.")),
    ]

    static func figuresNote(_ language: Language) -> String {
        language(
            "숫자는 모델이 쓰지 않아요. DART와 SEC에 낸 공시 데이터에서 그대로 가져와요.",
            "Figures never come from the model. They come straight from the data filed with DART and the SEC.")
    }

    // MARK: - Data

    static func dataHeading(_ language: Language) -> String { language("데이터", "Data") }
    static func build(_ language: Language) -> String { language("데이터 종류", "Data build") }

    enum Build: Sendable { case release, preview, development }

    static func buildValue(_ build: Build, _ language: Language) -> String {
        switch build {
        case .release: language("출시용", "Release")
        case .preview: language("미리보기", "Preview")
        case .development: language("개발용", "Development")
        }
    }

    /// The note under the data rows. A preview bundle reuses the approved preview note.
    static func buildNote(_ build: Build, _ language: Language) -> String {
        switch build {
        case .release:
            language("모든 요약은 운영자 승인을 거쳤어요.", "Every summary was approved by the owner.")
        case .preview:
            Copy.previewNote(language)
        case .development:
            language(
                "개발용 데이터예요. 아직 승인 전인 요약이 들어 있을 수 있어요.",
                "This is development data. It may hold summaries that are not approved yet.")
        }
    }

    static func version(_ language: Language) -> String { language("버전", "Version") }

    // MARK: - Good to know

    static func goodToKnowHeading(_ language: Language) -> String { language("알아 두세요", "Good to know") }

    static func noAdvice(_ language: Language) -> String {
        language(
            "공시에 적힌 내용만 전해요. 투자 조언은 하지 않아요.",
            "Footnote reports what the filings say. It gives no investment advice.")
    }

    static func offline(_ language: Language) -> String {
        language(
            "인터넷 없이 읽을 수 있어요. 원문을 열 때만 인터넷을 써요.",
            "Footnote works offline. It goes online only to open an original filing.")
    }

    /// The approved glossary heading for the refusal reasons, now on this screen.
    static func refusalsHeading(_ language: Language) -> String {
        language("비교할 수 없을 때", "When a comparison can’t be made")
    }

    // MARK: - The note under summaries

    /// The link after `PageCopy.howWritten` under every summary, to this screen.
    static func howWrittenLink(_ language: Language) -> String {
        language("만드는 과정 보기", "How it’s made")
    }
}

extension AboutCopy.Build {
    /// A development bundle may hold unapproved summaries; a preview bundle holds only
    /// approved ones but leaves filings out (D90); anything else is a release bundle.
    init(preview: Bool, allowUnapproved: Bool) {
        self = allowUnapproved ? .development : preview ? .preview : .release
    }
}
