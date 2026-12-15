import Foundation
import Testing
@testable import FootnoteKit

@Suite("Source links")
struct SourceLinkTests {
    @Test(arguments: [
        "https://dart.fss.or.kr/dsaf001/main.do?rcpNo=20261029800228",
        "https://www.sec.gov/Archives/edgar/data/320193/000032019326000026/aapl-20260926.htm",
    ])
    func opensDartAndEdgar(_ text: String) throws {
        let url = try #require(Links.source(text))
        #expect(url.absoluteString == text)
        #expect(Links.allows(url))
    }

    @Test(arguments: [
        "http://dart.fss.or.kr/dsaf001/main.do?rcpNo=1",
        "https://example.com/dsaf001/main.do",
        "https://sec.gov/Archives/edgar/data/1",
        "https://www.sec.gov.example.com/Archives",
        "https://dart.fss.or.kr.example.com/",
        "https://www.sec.gov:8443/Archives",
        "https://user@www.sec.gov/Archives",
        "https://user:secret@dart.fss.or.kr/",
        "https://www.sec.gov@example.com/",
        "https://www.sec.gov\\@example.com/",
        "https://example.com\\@www.sec.gov/",
        "https://www.sec.gov/Archives\n",
        " https://www.sec.gov/Archives",
        "https://WWW.SEC.GOV.example.com/",
        "javascript:alert(1)",
        "file:///etc/passwd",
        "tel:0000",
        "//www.sec.gov/Archives",
        "www.sec.gov/Archives",
        "",
    ])
    func refusesEverythingElse(_ text: String) {
        #expect(Links.source(text) == nil)
    }

    /// The in-app browser checks the address it is handed, whatever built it.
    @Test(arguments: [
        "http://www.sec.gov/Archives",
        "https://example.com/",
        "https://www.sec.gov.example.com/",
        "https://www.sec.gov:8443/Archives",
        "https://user@dart.fss.or.kr/",
    ])
    func theBrowserRefusesOtherAddresses(_ text: String) throws {
        #expect(!Links.allows(try #require(URL(string: text))))
    }

    @Test func everyBundledLinkIsAccepted() throws {
        let store = try BundleStore(contentsOf: Support.fixtureURL)
        #expect(!store.filings.isEmpty && !store.notices.isEmpty)
        for text in store.filings.map(\.sourceURL) + store.notices.map(\.sourceURL) {
            #expect(Links.source(text) != nil, "\(text)")
        }
        for company in store.companies {
            let url = try #require(Links.allFilings(of: company))
            #expect(Links.allows(url))
        }
    }

    /// A bundle from somewhere other than the exporter gets no link, and the page still opens.
    @Test func aLinkToAnotherHostIsNotOffered() throws {
        let filing = "dart:20260821000616"
        let store = try Support.editedFixture(
            "UPDATE filings SET source_url = 'https://example.com/dsaf001/main.do' WHERE id = '\(filing)'")
        let page = try #require(FilingPage(store: store, filingID: filing))
        #expect(page.source.url == nil)
        #expect(page.source.receiptNumber == "20260821000616")
    }
}
