// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import UIKit

/// The clipboard list while an entry is being moved. UITests/ClipboardDragTests.swift does the same with a real finger in the real
/// keyboard; these cover the rules quickly.
@MainActor
final class ClipboardPanelTests: XCTestCase {
    private var dir: URL!, store: ClipboardStore!, panel: ClipboardPanel!, window: UIWindow!

    override func setUp() async throws {
        KeyboardViewController.resourceBundle = Bundle(for: ClipboardPanelTests.self)
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-panel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = ClipboardStore(fileURL: file)
    }
    override func tearDown() async throws {
        panel?.removeFromSuperview(); panel = nil; window?.isHidden = true; window = nil
        try? FileManager.default.removeItem(at: dir)
    }

    private var file: URL { dir.appendingPathComponent("clipboard.json") }
    private var saved: [String] { ClipboardStore(fileURL: file).items.map { ($0.pinned ? "*" : "") + $0.text } }

    private func open(pinned: [String], recent: [String], height: CGFloat = 420) {
        for t in recent.reversed() { store.add(t) }
        for t in pinned.reversed() { store.add(t); store.togglePin(store.items.firstIndex { $0.text == t }!) }
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIViewController(); window.isHidden = false
        panel = ClipboardPanel(store: store, hasFullAccess: true)
        panel.frame = CGRect(x: 0, y: 400, width: 402, height: height)
        window.addSubview(panel)
        panel.layoutIfNeeded(); panel.table.layoutIfNeeded()
    }
    private func centre(_ row: Int) -> CGPoint {
        let r = panel.convert(panel.table.rectForRow(at: IndexPath(row: row, section: 0)), from: panel.table)
        return CGPoint(x: r.midX, y: r.midY)
    }
    private func drag(_ a: Int, to b: Int) {
        let to = centre(b).y
        XCTAssertTrue(panel.beginDrag(at: centre(a)))
        panel.moveDrag(to: to); panel.endDrag()
    }

    func testDragSavesOnlyWhenTheFingerLifts() {
        open(pinned: ["a", "b", "c"], recent: ["d"])
        let top = centre(0).y
        XCTAssertTrue(panel.beginDrag(at: centre(2)))
        panel.moveDrag(to: top)
        XCTAssertEqual(panel.rows.map(\.text), ["c", "a", "b", "d"])
        XCTAssertEqual(saved, ["*a", "*b", "*c", "d"])
        panel.endDrag()
        XCTAssertEqual(saved, ["*c", "*a", "*b", "d"])
        XCTAssertFalse(panel.isDragging)
    }

    func testCancelledDragPutsTheEntryBack() {
        open(pinned: ["a", "b"], recent: ["c"])
        let top = centre(0).y
        XCTAssertTrue(panel.beginDrag(at: centre(1))); panel.moveDrag(to: top); panel.cancelDrag()
        XCTAssertEqual(panel.rows.map(\.text), ["a", "b", "c"])
        XCTAssertEqual(saved, ["*a", "*b", "c"])
    }

    func testRecentEntryIsPinnedOnlyWhileItHoversAmongThePinnedOnes() {
        open(pinned: ["a", "b"], recent: ["c", "d"])
        let second = centre(1).y, home = centre(3).y
        XCTAssertTrue(panel.beginDrag(at: centre(3)))
        panel.moveDrag(to: second)
        XCTAssertEqual(panel.rows.map(\.text), ["a", "d", "b", "c"]); XCTAssertTrue(panel.rows[1].pinned)
        panel.moveDrag(to: home)
        XCTAssertEqual(panel.rows.map(\.text), ["a", "b", "c", "d"]); XCTAssertFalse(panel.rows[3].pinned)
        panel.endDrag()
        XCTAssertEqual(saved, ["*a", "*b", "c", "d"])
    }

    func testPinnedEntryStopsAtTheLastPinnedRow() {
        open(pinned: ["a", "b"], recent: ["c", "d"])
        drag(0, to: 3)
        XCTAssertEqual(saved, ["*b", "*a", "c", "d"])
    }

    /// At the keyboard's real height the list is a little longer than the panel. Moving its first entry must not scroll it.
    func testMovingTheFirstEntryDownDoesNotScrollTheList() {
        open(pinned: ["a", "b", "c"], recent: ["d"], height: 266)
        XCTAssertGreaterThan(panel.table.contentSize.height, panel.table.bounds.height, "the list has to be scrollable for this to mean anything")
        let offset = panel.table.contentOffset.y, first = centre(0).y, second = centre(1).y
        XCTAssertTrue(panel.beginDrag(at: centre(0)))
        for step in 0...10 { panel.moveDrag(to: first + (second + 14 - first) * CGFloat(step) / 10); panel.table.layoutIfNeeded() }
        XCTAssertEqual(panel.table.contentOffset.y, offset, accuracy: 0.5)
        panel.endDrag()
        XCTAssertEqual(saved, ["*b", "*a", "*c", "d"])
    }

    /// Entries differ in height (one or two lines). Moving past a taller one must not make them swap back and forth.
    func testDraggingPastATallerEntryIsSteady() {
        open(pinned: [], recent: ["a", String(repeating: "two lines of text ", count: 6), "c"])
        let start = centre(0), end = centre(1)
        XCTAssertTrue(panel.beginDrag(at: start))
        var orders: [[String]] = []
        for y in stride(from: start.y, through: end.y, by: 2) {
            panel.moveDrag(to: y); panel.moveDrag(to: y)
            let o = panel.rows.map(\.text); if orders.last != o { orders.append(o) }
        }
        XCTAssertEqual(orders.count, 2, "\(orders)")
        panel.endDrag()
        XCTAssertEqual(saved.first?.hasPrefix("two lines"), true)
    }

    func testASingleEntryCannotBeDragged() {
        open(pinned: ["a"], recent: [])
        XCTAssertFalse(panel.beginDrag(at: centre(0)))
    }

    /// A copy taken in while the list is on screen shifts the store under it. The entry that was shown is the one that moves or nothing does.
    func testStoreChangedDuringTheDragMovesNothing() {
        open(pinned: [], recent: ["a", "b", "c"])
        let top = centre(0).y
        XCTAssertTrue(panel.beginDrag(at: centre(2))); panel.moveDrag(to: top)
        store.add("new")
        panel.endDrag()
        XCTAssertEqual(saved, ["new", "a", "b", "c"])
    }

    func testVoiceOverMovesAnEntryOneRowAtATime() throws {
        open(pinned: ["a", "b"], recent: ["c"])
        func actions(_ row: Int) throws -> [UIAccessibilityCustomAction] {
            panel.table.layoutIfNeeded()
            return try XCTUnwrap(panel.table.cellForRow(at: IndexPath(row: row, section: 0))?.accessibilityCustomActions)
        }
        XCTAssertEqual(try actions(0).map(\.name), ["Move Down"])
        XCTAssertEqual(try actions(1).map(\.name), ["Move Up"])        // the last pinned one stays pinned
        XCTAssertEqual(try actions(2).map(\.name), ["Move Up"])
        let down = try actions(0)[0]
        XCTAssertTrue(try XCTUnwrap(down.actionHandler)(down))
        XCTAssertEqual(saved, ["*b", "*a", "c"])
    }
}
