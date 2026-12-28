#if os(macOS)
import AppKit
import Testing

/// The scheme's test action opens the app with a page in both columns. With SwiftUI's own Back
/// buttons the app stops there, before any test runs (D143).
@MainActor
@Suite("Mac Back button")
struct MacBackButtonTests {
    @Test(.timeLimit(.minutes(1)))
    func oneButtonClosesTheNewestPageFirst() async throws {
        try #require(await until { backs.count == 1 }, "\(backs.count) Back buttons with a page in both columns")
        try await Task.sleep(for: .milliseconds(500))
        let right = try #require(backs.count == 1 ? backs[0] : nil, "a second Back button joined later")

        try press(right)
        // The pressed item stays for a moment, so the count alone would not show the change.
        #expect(await until { backs.count == 1 && backs[0].itemIdentifier != right.itemIdentifier },
                "the middle column's page has no Back button of its own")

        try press(#require(backs.first))
        #expect(await until { backs.isEmpty }, "a Back button stayed on the first screen")
    }

    /// Only Back items are navigational; the sidebar, search and language items are not.
    private var backs: [NSToolbarItem] {
        let window = NSApp.windows.first { $0.toolbar != nil && !$0.isSheet }
        return window?.toolbar?.items.filter(\.isNavigational) ?? []
    }

    /// The item's entry in the toolbar's overflow menu runs the button's action, also while the
    /// app is not in front.
    private func press(_ item: NSToolbarItem) throws {
        let entry = try #require(item.menuFormRepresentation, "the Back item has no menu entry")
        #expect(NSApp.sendAction(try #require(entry.action), to: entry.target, from: entry))
    }

    private func until(_ ready: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if ready() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
#endif
