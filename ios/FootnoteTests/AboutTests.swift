import FootnoteKit
import Testing
@testable import Footnote

/// 앱 정보 / About (D130).
@MainActor
@Suite("About screen")
struct AboutTests {
    /// "Show the welcome again" closes the sheet and asks for the welcome once.
    @Test func showingTheGuideClosesTheSheetFirst() {
        let about = AboutModel(launch: nil)
        #expect(!about.isPresented)
        #expect(!about.takeGuideRequest())

        about.open()
        #expect(about.isPresented)
        about.showGuide()
        #expect(!about.isPresented)
        #expect(about.takeGuideRequest())
        #expect(!about.takeGuideRequest())
    }

    /// Closing the sheet with Done asks for nothing.
    @Test func closingAsksForNoGuide() {
        let about = AboutModel(launch: nil)
        about.open()
        about.isPresented = false
        #expect(!about.takeGuideRequest())
    }

    @Test func opensAtLaunchForTheAboutRoute() {
        #expect(AboutModel(launch: LaunchRoute(argument: "about")).isPresented)
        #expect(!AboutModel(launch: LaunchRoute(argument: "glossary")).isPresented)
        #expect(LaunchRoute(argument: "about")?.tab == .find)
    }

    @Test func buildKinds() {
        #expect(AboutCopy.Build(preview: false, allowUnapproved: false) == .release)
        #expect(AboutCopy.Build(preview: true, allowUnapproved: false) == .preview)
        #expect(AboutCopy.Build(preview: false, allowUnapproved: true) == .development)
        #expect(AboutCopy.buildNote(.preview, .ko) == Copy.previewNote(.ko))
    }

    /// The four steps run in order, from the model's draft to the owner's approval.
    @Test func fourStepsEndingInApproval() {
        #expect(AboutCopy.steps.count == 4)
        #expect(AboutCopy.steps.first?.title(.ko) == "모델이 초안을 써요")
        #expect(AboutCopy.steps.last?.title(.en) == "The owner approves")
        // `공시 표의 / 값을` broke between two words that belong together.
        #expect(AboutCopy.steps[0].body(.ko).contains("공시\u{00A0}표의\u{00A0}값을"))
    }

    /// The fixed copy has no digit and no em dash; the Korean is in 해요체.
    @Test func copyIsPlain() {
        for language in Language.allCases {
            var strings = [
                AboutCopy.title(language), AboutCopy.close(language), AboutCopy.openRow(language),
                AboutCopy.tagline(language), AboutCopy.processHeading(language), AboutCopy.figuresNote(language),
                AboutCopy.dataHeading(language), AboutCopy.build(language), AboutCopy.version(language),
                AboutCopy.goodToKnowHeading(language), AboutCopy.noAdvice(language), AboutCopy.offline(language),
                AboutCopy.refusalsHeading(language), AboutCopy.howWrittenLink(language),
                PageCopy.howWritten(language),
            ]
            for build in [AboutCopy.Build.release, .preview, .development] {
                strings += [AboutCopy.buildValue(build, language), AboutCopy.buildNote(build, language)]
            }
            for step in AboutCopy.steps { strings += [step.title(language), step.body(language)] }
            for string in strings {
                #expect(string.rangeOfCharacter(from: .decimalDigits) == nil, "\(string)")
                #expect(!string.contains("\u{2014}"), "\(string)")
                if language == .ko { #expect(!string.contains("합니다") && !string.contains("됩니다"), "\(string)") }
            }
        }
    }

    /// The data line breaks only after its separator, so `공시` never sits alone; joined with
    /// a space, the phrases are the line unchanged.
    @Test func dataLineBreaksAfterItsSeparator() throws {
        let date = try #require(CivilDate(year: 2026, month: 11, day: 19))
        for language in Language.allCases {
            let line = Copy.dataFooter(date, language)
            let phrases = AboutView.phrases(line)
            #expect(phrases.count == 2)
            #expect(phrases.joined(separator: " ") == line)
            #expect(phrases.first?.hasSuffix("·") == true)
        }
        #expect(AboutView.phrases(Copy.dataFooter(date, .ko)).last == "DART·SEC 공시")
        #expect(AboutView.phrases("one line") == ["one line"])
    }
}
