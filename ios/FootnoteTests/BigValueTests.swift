import FootnoteKit
import SwiftUI
import Testing
@testable import Footnote

/// D87: an amount never breaks inside itself, unit included. At the largest text size on the
/// iPhone 13 mini the headline `186조 2,545억원` broke as `2,545억` / `원`.
@MainActor
@Suite("Big value")
struct BigValueTests {
    /// The laid-out size of the Korean headline at the largest text size, given `width`.
    private func size(_ text: String, width: CGFloat) -> CGSize {
        let view = BigValue(text: text)
            .environment(\.language, .ko)
            .dynamicTypeSize(.accessibility5)
        #if os(iOS)
        let host = UIHostingController(rootView: view)
        #else
        let host = NSHostingController(rootView: view)
        #endif
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    @Test func amountNarrowerThanItselfStaysOnOneLine() {
        let line = size("2,545억원", width: 10_000)
        #expect(line.height > 0)
        let narrow = size("2,545억원", width: (line.width * 0.8).rounded(.down))
        #expect(narrow.height <= line.height + 1, "\(narrow) against one line \(line)")
    }

    @Test func headlineBreaksOnlyBetweenItsAmounts() {
        let line = size("2,545억원", width: 10_000)
        let headline = size("186조 2,545억원", width: (line.width * 0.8).rounded(.down))
        // Two lines, `186조` and `2,545억원`, never a third for the unit.
        #expect(headline.height < line.height * 2.5, "\(headline) against one line \(line)")
    }
}
