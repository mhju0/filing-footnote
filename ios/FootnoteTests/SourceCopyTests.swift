import FootnoteKit
import Testing
@testable import Footnote

@Suite("Source sentence copy")
struct SourceCopyTests {
    /// The source sentence disclosure (D101): the filing's language and name above the excerpt.
    @Test func sourceSentence() {
        #expect(SourceCopy.disclosure(count: 2, .ko) == "출처 문장")
        #expect(SourceCopy.disclosure(count: 1, .en) == "Source sentence")
        #expect(SourceCopy.disclosure(count: 2, .en) == "Source sentences")
        let name = "자기주식 취득 결정"
        #expect(SourceCopy.caption(excerptLanguage: .ko, filingName: name, .ko) == "한국어 원문\u{00A0}· 자기주식 취득 결정")
        #expect(SourceCopy.caption(excerptLanguage: .ko, filingName: name, .en) == "Korean original\u{00A0}· 자기주식 취득 결정")
        #expect(SourceCopy.caption(excerptLanguage: .en, filingName: "8-K", .ko) == "영어 원문\u{00A0}· 8-K")
        for language in [Language.ko, .en] {
            let hasDigit = SourceCopy.template(language).contains { $0.isNumber }
            #expect(!hasDigit)
        }
    }

    /// D122: the trailing mark on a sourced line and the header's one control for all lines.
    @Test func lighterSourceRows() {
        #expect(SourceCopy.mark(.ko) == "출처")
        #expect(SourceCopy.mark(.en) == "Source")
        #expect(SourceCopy.toggleAll(open: false, .ko) == "출처 모두 보기")
        #expect(SourceCopy.toggleAll(open: true, .ko) == "출처 모두 접기")
        #expect(SourceCopy.toggleAll(open: false, .en) == "Show all sources")
        #expect(SourceCopy.toggleAll(open: true, .en) == "Hide all sources")
    }

    /// The lines "show all" opens are exactly the lines with a source.
    @Test func showAllOpensTheSourcedLinesOnly() {
        let sources: [LineSource?] = [.template, nil, .excerpts(["원문"], language: .ko)]
        #expect(SourcedSentenceRows.sourcedIndices(sources) == [0, 2])
        #expect(SourcedSentenceRows.initiallyExpanded(sources).isEmpty)
    }
}
