// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

/// Drags clipboard entries in the real keyboard extension, the way a finger does, and checks the order the keyboard saved.
///
/// Simulator only: the entries are written straight into the keyboard's own container before it opens, so nothing depends on
/// Full Access or the paste prompt. KeyStone has to be in the simulator's keyboard list; Tools/test-clipboard-drag.sh does that and
/// runs these tests.
@MainActor
final class ClipboardDragTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    // MARK: Moving entries

    /// The plain case: hold a pinned entry, drag it to the top, let go.
    func testHoldAndDragMovesAPinnedEntry() throws {
        try openClipboard(pinned: ["alpha", "bravo", "charlie"], recent: ["delta"])
        drag("charlie", above: "alpha")
        expectOrder(pinned: ["charlie", "alpha", "bravo"], recent: ["delta"])
        // The new order is what the panel shows the next time it opens.
        app.buttons["panelDone"].firstMatch.tap()
        openPanel()
        XCTAssertLessThan(row("charlie").frame.midY, row("alpha").frame.midY)
        XCTAssertLessThan(row("alpha").frame.midY, row("bravo").frame.midY)
        shot("reopened")
    }

    func testHoldAndDragMovesAPinnedEntryDown() throws {
        try openClipboard(pinned: ["alpha", "bravo", "charlie"], recent: ["delta"])
        drag("alpha", below: "bravo")
        expectOrder(pinned: ["bravo", "alpha", "charlie"], recent: ["delta"])
    }

    /// Entries that are not pinned move too.
    func testHoldAndDragMovesARecentEntry() throws {
        try openClipboard(pinned: [], recent: ["alpha", "bravo", "charlie"])
        drag("charlie", above: "alpha")
        expectOrder(pinned: [], recent: ["charlie", "alpha", "bravo"])
    }

    /// The handle needs no hold: put a finger on it and move.
    func testHandleDragsAtOnce() throws {
        try openClipboard(pinned: [], recent: ["alpha", "bravo", "charlie"])
        let from = handle("alpha"), to = handle("charlie").withOffset(CGVector(dx: 0, dy: 14))
        from.press(forDuration: 0.02, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.3)
        expectOrder(pinned: [], recent: ["bravo", "charlie", "alpha"])
        XCTAssertFalse(app.buttons["Delete"].firstMatch.exists)
    }

    func testDraggingARecentEntryAmongThePinnedOnesPinsItThere() throws {
        try openClipboard(pinned: ["alpha", "bravo"], recent: ["charlie", "delta"])
        drag("charlie", above: "bravo")
        expectOrder(pinned: ["alpha", "charlie", "bravo"], recent: ["delta"])
    }

    /// Dragging never unpins: a pinned entry pulled below the others stops as the last pinned one.
    func testDraggingAPinnedEntryPastThePinnedOnesKeepsItPinned() throws {
        try openClipboard(pinned: ["alpha", "bravo"], recent: ["charlie", "delta"])
        drag("alpha", below: "charlie")
        expectOrder(pinned: ["bravo", "alpha"], recent: ["charlie", "delta"])
    }

    /// Holding an entry at the bottom edge scrolls the list under it, so it can go further than one screen.
    func testHoldingAtTheEdgeScrolls() throws {
        let names = (0..<14).map { "entry \(Character(UnicodeScalar(UInt8(97 + $0))))" }
        try openClipboard(pinned: [], recent: names)
        let first = row(names[0])
        let bottom = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: first.frame.midX, dy: listBottom - 6))
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.9, thenDragTo: bottom, withVelocity: .default, thenHoldForDuration: 5)
        sleep(1); shot("edge-scrolled")
        let saved = try savedOrder().map(\.text)
        let place = try XCTUnwrap(saved.firstIndex(of: names[0]))
        print("PROBE edge scroll: \(names[0]) ended at row \(place)")
        XCTAssertGreaterThan(place, 6, "the list did not scroll under the entry")
        XCTAssertEqual(saved.filter { $0 != names[0] }, Array(names.dropFirst()))
    }

    // MARK: What has to keep working

    /// A plain drag on the text still scrolls and moves nothing.
    func testScrollingStillScrolls() throws {
        let names = (0..<14).map { "entry \(Character(UnicodeScalar(UInt8(97 + $0))))" }
        try openClipboard(pinned: [], recent: names)
        let el = row(names[2]), before = el.frame.midY
        let from = el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -70)), withVelocity: .default, thenHoldForDuration: 0.2)
        sleep(1); shot("scrolled")
        XCTAssertTrue(!el.exists || el.frame.midY < before - 30, "the list did not scroll")
        XCTAssertEqual(try savedOrder().map(\.text), names)
    }

    func testSwipeActionsStillPin() throws {
        try openClipboard(pinned: ["alpha"], recent: ["bravo", "charlie"])
        row("charlie").swipeLeft()
        let pin = app.buttons["Pin"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 4), "no swipe actions"); shot("swiped")
        XCTAssertTrue(app.buttons["Edit"].firstMatch.exists); XCTAssertTrue(app.buttons["Delete"].firstMatch.exists)
        pin.tap()
        expectOrder(pinned: ["charlie", "alpha"], recent: ["bravo"])
    }

    /// The handle is part of the row: swiping left from it opens the same actions.
    func testSwipingFromTheHandleOpensTheActions() throws {
        try openClipboard(pinned: [], recent: ["alpha", "bravo"])
        let from = handle("alpha")
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: -200, dy: 0)), withVelocity: .default, thenHoldForDuration: 0.1)
        XCTAssertTrue(app.buttons["Delete"].firstMatch.waitForExistence(timeout: 4), "no swipe actions")
        XCTAssertEqual(try savedOrder().map(\.text), ["alpha", "bravo"])
    }

    func testTapStillInserts() throws {
        try openClipboard(pinned: ["alpha"], recent: ["bravo"])
        row("bravo").tap(); sleep(1)
        XCTAssertTrue((field.value as? String ?? "").contains("bravo"), "typed: \(field.value as? String ?? "nil")")
        XCTAssertEqual(try savedOrder().map(\.text), ["alpha", "bravo"])
    }

    // MARK: Driving the keyboard

    private var field: XCUIElement { app.descendants(matching: .any)["tryfield"] }
    private func row(_ text: String) -> XCUIElement { app.staticTexts[text].firstMatch }
    private func handle(_ text: String) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width - 34, dy: row(text).frame.midY))
    }
    /// The bottom of the clipboard list, just above the strip with the globe.
    private var listBottom: CGFloat {
        let globe = app.buttons["Next keyboard"].firstMatch
        return globe.exists ? globe.frame.minY : app.frame.height - 75
    }

    private func drag(_ text: String, above other: String) { drag(text, to: other, dy: -14) }
    private func drag(_ text: String, below other: String) { drag(text, to: other, dy: 14) }
    private func drag(_ text: String, to other: String, dy: CGFloat) {
        let a = row(text), b = row(other)
        XCTAssertTrue(a.exists && b.exists)
        shot("before-drag")
        a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.9, thenDragTo: b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: dy)),
                   withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1); shot("after-drag")
    }

    private func showKeyboard() {
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap()
        // Step through the keyboards until KeyStone (which has an undo button) is showing.
        var n = 0
        while !app.buttons["undo"].firstMatch.waitForExistence(timeout: 4) && n < 6 {
            let globe = app.buttons["Next keyboard"].firstMatch
            if globe.exists { globe.tap() } else { field.tap() }
            n += 1
        }
        if !app.buttons["undo"].firstMatch.exists { shot("no-keyboard"); print("PROBE buttons: \(app.buttons.allElementsBoundByIndex.map(\.label).prefix(40))") }
        XCTAssertTrue(app.buttons["undo"].firstMatch.exists, "the KeyStone keyboard is not showing")
    }
    private func openPanel() {
        let clip = app.buttons["clipboard"].firstMatch
        if !clip.waitForExistence(timeout: 3), app.buttons["showTools"].firstMatch.exists { app.buttons["showTools"].firstMatch.tap() }
        XCTAssertTrue(clip.waitForExistence(timeout: 5), "no clipboard button")
        clip.tap()
        XCTAssertTrue(app.buttons["panelDone"].firstMatch.waitForExistence(timeout: 5), "the clipboard did not open")
        sleep(1)
    }
    private func openClipboard(pinned: [String], recent: [String]) throws {
        if (try? clipboardFile()) == nil { showKeyboard(); app.terminate(); sleep(1) }      // the first run creates the keyboard's container
        let entries = pinned.map { Entry(text: $0, pinned: true, date: 720_000_000) } + recent.map { Entry(text: $0, pinned: false, date: 720_000_000) }
        let url = try clipboardFile()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: recentFile(url))          // what an earlier test left
        try JSONEncoder().encode(entries).write(to: url)
        app.terminate(); showKeyboard(); openPanel()
        XCTAssertTrue(row((pinned + recent)[0]).waitForExistence(timeout: 5), "the seeded entries are not showing")
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    // MARK: The keyboard's saved file

    private struct Entry: Codable { var text: String; var pinned: Bool; var date: Double }
    private struct Missing: Error, CustomStringConvertible { let description: String }

    private func clipboardFile() throws -> URL {
        guard let data = ProcessInfo.processInfo.environment["SIMULATOR_SHARED_RESOURCES_DIRECTORY"] else { throw XCTSkip("simulator only") }
        let containers = URL(fileURLWithPath: data).appendingPathComponent("Containers/Data/PluginKitPlugin")
        for dir in (try? FileManager.default.contentsOfDirectory(at: containers, includingPropertiesForKeys: nil)) ?? [] {
            let meta = dir.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            guard let info = NSDictionary(contentsOf: meta), info["MCMMetadataIdentifier"] as? String == "com.wemiller.keystone.keyboard" else { continue }
            return dir.appendingPathComponent("Library/Application Support/clipboard.json")
        }
        throw Missing(description: "the keyboard has no container yet")
    }
    /// Recent entries are kept beside the pinned ones, in a file of their own.
    private func recentFile(_ pinned: URL) -> URL { pinned.deletingLastPathComponent().appendingPathComponent("clipboard-recent.json") }
    /// What the keyboard has saved, pinned entries first. Before it first saves, the recent entries are still in the one file.
    private func savedOrder() throws -> [Entry] {
        let url = try clipboardFile()
        let recent = (try? Data(contentsOf: recentFile(url))).map { try? JSONDecoder().decode([Entry].self, from: $0) } ?? nil
        return try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url)) + (recent ?? [])
    }
    private func expectOrder(pinned: [String], recent: [String], file: StaticString = #filePath, line: UInt = #line) {
        let saved = (try? savedOrder()) ?? []
        print("PROBE saved: \(saved.map { ($0.pinned ? "*" : "") + $0.text })")
        XCTAssertEqual(saved.filter(\.pinned).map(\.text), pinned, "pinned order", file: file, line: line)
        XCTAssertEqual(saved.filter { !$0.pinned }.map(\.text), recent, "recent order", file: file, line: line)
        let shown = (pinned + recent).map { row($0).frame.midY }
        XCTAssertEqual(shown, shown.sorted(), "the list shows another order than it saved", file: file, line: line)
    }
}
