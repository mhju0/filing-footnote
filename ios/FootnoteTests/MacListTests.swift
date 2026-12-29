#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import Footnote

/// Each case here once emptied the right column.
@MainActor
@Suite("Mac lists")
struct MacListTests {
    /// A company's name and a scroll target carry text ids, like the filings.
    @Test(.timeLimit(.minutes(1)))
    func arrowKeysStopOnlyAtSelectableRows() async throws {
        let choice = Choice()
        let window = window(showing: choice)
        defer { window.close() }
        let table = try table(in: window)
        window.makeFirstResponder(table)

        try await press(NSDownArrowFunctionKey, code: 125, in: table)
        #expect(choice.value == "Samsung filing")
        try await press(NSDownArrowFunctionKey, code: 125, in: table)
        #expect(choice.value == "Samsung filing", "past the last filing")
        try await press(NSUpArrowFunctionKey, code: 126, in: table)
        #expect(choice.value == "Apple filing")
        try await press(NSUpArrowFunctionKey, code: 126, in: table)
        #expect(choice.value == "Apple filing", "above the first filing")
    }

    /// As after a click on empty space or on a link row.
    @Test(.timeLimit(.minutes(1)))
    func theChoiceStaysWhenNoRowIsSelected() async throws {
        let choice = Choice()
        let window = window(showing: choice)
        defer { window.close() }
        let table = try table(in: window)
        try #require(table.selectedRow >= 0, "the chosen row is not selected")

        table.deselectAll(nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(choice.value == "Apple filing")
    }

    private func window(showing choice: Choice) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 500),
                              styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SampleList(choice: choice))
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func table(in window: NSWindow) throws -> NSTableView {
        try #require(window.contentView.flatMap(table(in:)), "the list has no table")
    }

    private func table(in view: NSView) -> NSTableView? {
        view as? NSTableView ?? view.subviews.lazy.compactMap(table(in:)).first
    }

    private func press(_ key: Int, code: UInt16, in table: NSTableView) async throws {
        let text = String(Character(try #require(UnicodeScalar(key))))
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0,
            windowNumber: table.window?.windowNumber ?? 0, context: nil, characters: text,
            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
        table.keyDown(with: event)
        try await Task.sleep(for: .milliseconds(200))
    }
}

@MainActor @Observable private final class Choice {
    var value: String? = "Apple filing"
}

private struct SampleList: View {
    @Bindable var choice: Choice

    var body: some View {
        SelectionList(selection: $choice.value) {
            Text("Top").id("top")
            ForEach(["Apple", "Samsung"], id: \.self) { company in
                Text(company)
                SelectableRow(value: "\(company) filing", selection: $choice.value, route: .company(company)) {
                    Text("Filing")
                }
            }
            Text("End").id("end")
        }
    }
}
#endif
