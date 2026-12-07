import FootnoteKit
import Foundation

/// Copy around "Ask about this company" (D99). The questions and the answer sentences are
/// FootnoteKit's fixed text (`contracts/company-questions.json`); these are the labels
/// around them.
enum AskCopy {
    static func sectionTitle(_ language: Language) -> String {
        language("질문", "Questions")
    }

    static func sectionNote(_ language: Language) -> String {
        language("답은 이 앱에 담긴 공시로만 만들어요.", "Answers come only from the filings in this app.")
    }

    static func chipHint(_ language: Language) -> String {
        language("답을 열어요", "Opens the answer")
    }

    // Typed questions on iPad and Mac (D108). Wording approved by the owner on 2026-11-27.

    static func typedPlaceholder(_ language: Language) -> String {
        language("질문을 직접 입력해 보세요", "Type a question")
    }

    /// The field's VoiceOver label, which stays once the placeholder is gone.
    static func typedFieldLabel(_ language: Language) -> String {
        language("질문 입력", "Your question")
    }

    static func typedSubmit(_ language: Language) -> String { language("묻기", "Ask") }

    /// Read while the model picks a question.
    static func typedWorking(_ language: Language) -> String {
        language("질문을 찾고 있어요", "Finding the question")
    }

    /// When none of the fixed questions fits.
    static func typedNone(_ language: Language) -> String {
        language("이 질문에는 답할 수 없어요. 아래 질문 중에서 골라 주세요.",
                 "This app can't answer that. Pick one of the questions below.")
    }

    static func typedNote(_ language: Language) -> String {
        language("입력한 질문은 아래 질문 중 가장 가까운 질문으로 답해요. 질문은 이 기기 안에서만 처리돼요.",
                 "Your question is answered as the closest of the questions below. It never leaves this device.")
    }

    static func business(_ language: Language) -> String {
        language("회사가 밝힌 사업", "The business, in the company's words")
    }

    static func outlook(_ language: Language) -> String {
        language("회사의 전망 공시", "The company's outlook filing")
    }

    /// Above each outlook filing: whose words these are, and when they were filed.
    static func outlookAttribution(_ date: CivilDate, _ language: Language) -> String {
        let day = Formatting.fullDate(date, language: language)
        return language("회사가 \(day) 공시에서 밝혔어요", "The company said this in its filing of \(day)")
    }

    static func related(_ language: Language) -> String {
        language("공시로 답할 수 있는 질문", "Questions the filings can answer")
    }

    /// A figure the report does not state: said, never shown as zero.
    static func notInReport(_ language: Language) -> String {
        language("보고서에 없어요", "Not in the report")
    }

    static func source(_ language: Language) -> String { language("출처", "Source") }

    static func quarterHeading(_ figures: AnswerFigures, _ language: Language) -> String {
        let period = PageCopy.quarterPeriod(start: figures.period.start, end: figures.period.end, language)
        return [language("최근 분기 보고서", "Latest quarterly report"), period, PageCopy.basisName(figures.basis, language)]
            .compactMap { $0 }.joined(separator: Copy.dot)
    }

    /// Above a year's figures: `최근 회계연도 · 2025 회계연도 · 연결 기준`.
    static func yearHeading(_ fiscalYear: Int, basis: String, _ language: Language) -> String {
        var parts = [language("최근 회계연도", "Latest fiscal year"), PageCopy.fiscalYear(fiscalYear, language)]
        if let name = PageCopy.basisName(basis, language) { parts.append(name) }
        return parts.joined(separator: Copy.dot)
    }

    /// Under a figures block: the period compared with, then what a tap shows.
    static func figuresNote(prior: AnswerPeriod?, _ language: Language) -> String {
        let tap = language("숫자를 누르면 정확한 금액을 볼 수 있어요.", "Tap a figure to see the exact amount.")
        guard let prior else { return tap }
        let period = Formatting.period(prior.start, prior.end, language: language)
        return language("비교 기간: \(period). ", "Compared with \(period). ") + tap
    }

    /// The line under a figure: the change in sign and word, or why there is none.
    static func change(_ row: AnswerFigureRow, _ language: Language) -> String? {
        switch row.change {
        case .result(let percent)?: Formatting.percentChange(percent, language: language)
        case .refusal(let refusal)?: PageCopy.refusal(refusal, language)
        case nil: nil
        }
    }

    /// The exact amounts a tap reveals: this period, then the same period a year earlier.
    static func exactLines(_ row: AnswerFigureRow, _ language: Language) -> [String] {
        var lines: [String] = []
        if let current = row.current {
            lines.append(language("이번 기간 ", "This period ") + exact(current, language))
        }
        if let prior = row.prior {
            lines.append(language("작년 같은 기간 ", "A year earlier ") + exact(prior, language))
        }
        return lines
    }

    /// The text with its last words joined by no-break spaces, so a wrapped sentence never
    /// leaves one or two words alone on its last line: three words when the text has five
    /// or more, else two, and fewer when the joined words would be long. Display only; the
    /// words are unchanged.
    static func keepingTail(_ text: String) -> String {
        var words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard words.count >= 3 else { return text }
        var count = words.count >= 5 ? 3 : 2
        while count > 1 && words.suffix(count).joined(separator: " ").count > 24 { count -= 1 }
        guard count > 1 else { return text }
        let tail = words.suffix(count).joined(separator: "\u{00A0}")
        words.removeLast(count)
        return (words + [tail]).joined(separator: " ")
    }

    /// A question that wraps, if at all, only between two halves of about equal length
    /// (`이 주식` / `사도 될까요?`): the words inside each half are joined by no-break spaces.
    static func balanced(_ text: String) -> String {
        halves(text).map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " ")
    }

    /// A short text in two phrases of about equal length. With three or more words the
    /// second phrase has at least two, unless its last word is long enough to stand alone
    /// (`What are the` / `fundamentals?`).
    static func halves(_ text: String) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 1 else { return [text] }
        let alone = words.count < 3 || words[words.count - 1].count >= 10
        let last = alone ? words.count - 1 : words.count - 2
        let cut = (1...last).min { a, b in
            abs(2 * words[..<a].joined(separator: " ").count - text.count)
                < abs(2 * words[..<b].joined(separator: " ").count - text.count)
        } ?? 1
        return [words[..<cut].joined(separator: " "), words[cut...].joined(separator: " ")]
    }

    static func shortened(_ amount: AnswerAmount, _ language: Language) -> String {
        Formatting.amount(amount.value, currency: amount.currency ?? amount.unit, language: language)
    }

    static func exact(_ amount: AnswerAmount, _ language: Language) -> String {
        PageCopy.exact(amount.value, unit: amount.unit, currency: amount.currency, language)
    }

    /// What VoiceOver reads for a figure: name, exact amount, then the change in words.
    static func spoken(_ row: AnswerFigureRow, _ language: Language) -> String {
        var parts = [row.metric.name(language)]
        guard let current = row.current else { return (parts + [notInReport(language)]).joined(separator: ", ") }
        parts.append(exact(current, language))
        switch row.change {
        case .result(let percent)?: parts.append(Formatting.percentChangeSpoken(percent, language: language))
        case .refusal(let refusal)?: parts.append(PageCopy.refusal(refusal, language))
        case nil: break
        }
        return parts.joined(separator: ", ")
    }
}
