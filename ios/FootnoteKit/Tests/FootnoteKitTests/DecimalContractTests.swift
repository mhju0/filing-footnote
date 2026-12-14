import Foundation
import Testing
import FootnoteKit

@Test func canonicalDecimalContract() throws {
    let url = try #require(Bundle.module.url(forResource: "decimal-text", withExtension: "json",
                                             subdirectory: "Contracts"))
    let cases = try JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: url))
    for (text, accepted) in cases {
        let value = DecimalText.parseCanonical(text)
        #expect((value != nil) == accepted)
        if let value { #expect(DecimalText.canonical(value) == text) }
    }
}
