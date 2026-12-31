// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import KeyStoneCore

/// The plans screen (App/Suite/PaywallContent.swift) says what Pro adds and what is free. These are the same facts, read from the keyboard.
@MainActor
final class PaywallClaimsTests: KeyboardTestCase {
    override func tearDown() async throws {
        ProStore.shared.setTestOverride(true)
        try await super.tearDown()
    }

    /// "Eight are ready": every theme but the system one.
    func testEightThemesArePartOfPro() {
        XCTAssertEqual(ProCatalog.freeThemes, ["system"])
        XCTAssertEqual(Theme.all.filter { !ProCatalog.freeThemes.contains($0.id) }.count, 8)
    }

    /// Without Pro a theme picked before goes back to the system one, and the keys are solid.
    func testWithoutProTheKeyboardIsTheSystemTheme() {
        ProStore.shared.setTestOverride(false)
        Settings.shared.themeID = "midnight"; Settings.shared.keyClear = 0.5
        defer { Settings.shared.themeID = "system"; Settings.shared.keyClear = 0 }
        XCTAssertEqual(Theme.current.id, "system")
        XCTAssertEqual(Theme.keyAlpha, 1)
        ProStore.shared.setTestOverride(true)
        XCTAssertEqual(Theme.current.id, "midnight")
    }

    /// "Your last 30 copies": thirty, and pinned ones on top of that.
    func testTheClipboardKeepsThirtyCopiesAndEveryPinnedOne() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("claims-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = ClipboardStore(fileURL: file)
        store.add("kept"); store.togglePin(0)
        for n in 1...40 { store.add("copy \(n)") }
        XCTAssertEqual(store.items.count, 31)
        XCTAssertEqual(store.items.first?.text, "kept")
        XCTAssertEqual(store.items.last?.text, "copy 11")
    }

    /// "A page of symbols with its own tab key", and both are behind Pro.
    func testTheSymbolPageHasATabKeyAndIsPartOfPro() {
        func pageHasTab() -> Bool { kb.grid.rows.contains { $0.keys.contains { $0.spec.kind == .tab } } }
        ProStore.shared.setTestOverride(false)
        kb.bar.onTool?(.developer)
        XCTAssertTrue(kb.panel is ProPanel)
        kb.dismissPanel()
        XCTAssertFalse(pageHasTab())
        ProStore.shared.setTestOverride(true)
        kb.bar.onTool?(.developer); layout()
        XCTAssertTrue(pageHasTab())
        kb.bar.onTool?(.developer)
    }

    func testClipboardHistoryAndGifsArePartOfPro() {
        ProStore.shared.setTestOverride(false)
        for tool in [SuggestionBar.Tool.clipboard, .gif] {
            kb.bar.onTool?(tool)
            XCTAssertTrue(kb.panel is ProPanel, "\(tool)")
            kb.dismissPanel()
        }
    }

    /// "Free for everyone: swipe typing, suggestions, emoji and the number row."
    func testWhatIsFreeWorksWithoutPro() {
        ProStore.shared.setTestOverride(false)
        type("hello ")
        XCTAssertEqual(text.lowercased(), "hello ")
        kb.bar.onTool?(.emoji)
        XCTAssertFalse(kb.panel is ProPanel)
        kb.dismissPanel()
        XCTAssertTrue(Settings.shared.swipeTyping && Settings.shared.suggestions)
    }
}
