// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import KeyStoneCore

/// Clipboard history: pinned order, editing, and reading files written by earlier versions.
final class ClipboardStoreTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: dir) }

    private var file: URL { dir.appendingPathComponent("clipboard.json") }
    private func store() -> ClipboardStore { ClipboardStore(fileURL: file) }
    private func texts(_ s: ClipboardStore) -> [String] { s.items.map(\.text) }
    private func pinnedTexts(_ s: ClipboardStore) -> [String] { s.items.filter(\.pinned).map(\.text) }

    /// Three pinned entries (a, b, c in that order) followed by two recent ones.
    private func seeded() -> ClipboardStore {
        let s = store()
        for t in ["recent-old", "c", "b", "a", "recent-new"] { s.add(t) }
        // add inserts newest first, so the list is recent-new, a, b, c, recent-old. Pin c, b, a: each pin goes to the top.
        for t in ["c", "b", "a"] { s.togglePin(s.items.firstIndex { $0.text == t }!) }
        XCTAssertEqual(pinnedTexts(s), ["a", "b", "c"])
        return s
    }

    // MARK: Reordering

    func testMovePinnedPersistsAcrossReload() {
        let s = seeded()
        XCTAssertTrue(s.movePinned(from: 2, to: 0))
        XCTAssertEqual(pinnedTexts(s), ["c", "a", "b"])
        XCTAssertEqual(pinnedTexts(store()), ["c", "a", "b"])
        XCTAssertTrue(s.movePinned(from: 0, to: 2))
        XCTAssertEqual(pinnedTexts(store()), ["a", "b", "c"])
    }

    func testMovePinnedLeavesRecentEntriesAlone() {
        let s = seeded()
        let recent = s.items.filter { !$0.pinned }.map(\.text)
        s.movePinned(from: 0, to: 2)
        XCTAssertEqual(s.items.filter { !$0.pinned }.map(\.text), recent)
        XCTAssertEqual(Array(texts(s).prefix(3)), pinnedTexts(s))
    }

    func testMovePinnedRejectsUnpinnedAndOutOfRangeRows() {
        let s = seeded()
        let before = texts(s)
        XCTAssertFalse(s.movePinned(from: 0, to: 3))      // 3 is a recent entry
        XCTAssertFalse(s.movePinned(from: 4, to: 0))      // 4 is a recent entry
        XCTAssertFalse(s.movePinned(from: -1, to: 0))
        XCTAssertFalse(s.movePinned(from: 0, to: 99))
        XCTAssertEqual(texts(s), before)
        XCTAssertEqual(texts(store()), before)
    }

    func testNewCopiesAndPinningKeepTheCustomPinnedOrder() {
        let s = seeded()
        s.movePinned(from: 2, to: 0)                        // c, a, b
        s.add("fresh copy")
        XCTAssertEqual(pinnedTexts(store()), ["c", "a", "b"])
        XCTAssertEqual(s.items[3].text, "fresh copy")       // new copies land below the pinned ones
        s.togglePin(3)                                     // pinning puts it at the top of the pinned ones
        XCTAssertEqual(pinnedTexts(store()), ["fresh copy", "c", "a", "b"])
        s.togglePin(s.items.firstIndex { $0.text == "c" }!)   // unpin c: the rest keep their order
        XCTAssertEqual(pinnedTexts(store()), ["fresh copy", "a", "b"])
        XCTAssertEqual(s.items[3].text, "c")
    }

    // MARK: Editing

    func testEditUnpinnedEntryKeepsItsRow() {
        let s = seeded()
        let row = s.items.firstIndex { $0.text == "recent-new" }!
        XCTAssertEqual(s.update(row, text: "  edited recent  "), .saved)
        XCTAssertEqual(s.items[row].text, "edited recent")  // trimmed like a captured copy
        XCTAssertFalse(s.items[row].pinned)
        XCTAssertEqual(texts(store()), texts(s))
        XCTAssertEqual(pinnedTexts(store()), ["a", "b", "c"])
    }

    func testEditPinnedEntryKeepsPinnedStateAndCustomOrder() {
        let s = seeded()
        s.movePinned(from: 2, to: 0)                        // c, a, b
        XCTAssertEqual(s.update(1, text: "a edited"), .saved)
        XCTAssertTrue(s.items[1].pinned)
        XCTAssertEqual(pinnedTexts(store()), ["c", "a edited", "b"])
    }

    func testEditRejectsEmptyOrWhitespaceOnlyText() {
        let s = seeded()
        let before = texts(s)
        XCTAssertEqual(s.update(0, text: ""), .empty)
        XCTAssertEqual(s.update(0, text: "   \n\t "), .empty)
        XCTAssertEqual(s.update(42, text: "x"), .missing)
        XCTAssertEqual(s.update(0, text: String(repeating: "x", count: ClipboardStore.maxLength + 1)), .tooLong)
        XCTAssertEqual(texts(s), before)
        XCTAssertEqual(texts(store()), before)
    }

    func testEditToUnchangedTextIsANoOp() {
        let s = seeded()
        let date = s.items[1].date
        XCTAssertEqual(s.update(1, text: "b"), .unchanged)
        XCTAssertEqual(s.items[1].date, date)
    }

    func testEditMergesADuplicateRecentEntry() {
        let s = seeded()
        let row = s.items.firstIndex { $0.text == "recent-old" }!
        XCTAssertEqual(s.update(row, text: "recent-new"), .saved)
        XCTAssertEqual(texts(store()).filter { $0 == "recent-new" }.count, 1)
        XCTAssertFalse(s.items.first { $0.text == "recent-new" }!.pinned)
    }

    func testEditOfRecentEntryToMatchAPinnedOneStaysPinnedInItsPlace() {
        let s = seeded()
        s.movePinned(from: 2, to: 0)                        // c, a, b
        let row = s.items.firstIndex { $0.text == "recent-new" }!
        XCTAssertEqual(s.update(row, text: "a"), .saved)
        XCTAssertEqual(pinnedTexts(store()), ["c", "a", "b"])
        XCTAssertEqual(texts(store()).filter { $0 == "a" }.count, 1)
        XCTAssertFalse(s.items.contains { $0.text == "recent-new" })
    }

    func testEditOfPinnedEntryToMatchAnotherPinnedOneKeepsItsOwnPlace() {
        let s = seeded()
        XCTAssertEqual(s.update(0, text: "c"), .saved)     // a becomes c
        XCTAssertEqual(pinnedTexts(store()), ["c", "b"])
    }

    // MARK: Moving any entry

    func testMoveRecentEntryAmongRecentOnesPersists() {
        let s = seeded()                                    // a, b, c pinned, then recent-new, recent-old
        XCTAssertTrue(s.move(from: 4, to: 3))
        XCTAssertEqual(texts(store()), ["a", "b", "c", "recent-old", "recent-new"])
        XCTAssertEqual(store().pinnedCount, 3)
    }

    func testMoveRecentEntryAmongPinnedOnesPinsItThere() {
        let s = seeded()
        XCTAssertTrue(s.move(from: 3, to: 1))
        XCTAssertEqual(pinnedTexts(store()), ["a", "recent-new", "b", "c"])
        XCTAssertEqual(texts(store()).last, "recent-old")
    }

    func testMoveRecentEntryRightBelowThePinnedOnesStaysRecent() {
        let s = seeded()
        XCTAssertTrue(s.move(from: 4, to: 3))
        XCTAssertFalse(s.items[3].pinned)
    }

    func testMovePinnedEntryPastThePinnedOnesStopsAtTheLastPinnedRow() {
        let s = seeded()
        XCTAssertTrue(s.move(from: 0, to: 4))
        XCTAssertEqual(pinnedTexts(store()), ["b", "c", "a"])
        XCTAssertEqual(store().pinnedCount, 3)
    }

    func testMoveRejectsRowsOutsideTheList() {
        let s = seeded(), before = texts(s)
        XCTAssertFalse(s.move(from: 0, to: 9)); XCTAssertFalse(s.move(from: -1, to: 0)); XCTAssertFalse(s.move(from: 9, to: 0))
        XCTAssertEqual(texts(s), before)
    }

    // MARK: Backward compatibility

    func testReadsClipboardFileWrittenByEarlierVersion() throws {
        // Exactly what earlier builds wrote: [{text, pinned, date}], pinned entries first, dates as seconds since 2001.
        let legacy = """
        [{"text":"second pin","pinned":true,"date":720000000},
         {"pinned":true,"date":721000000,"text":"first pin"},
         {"text":"older copy","pinned":false,"date":719000000},
         {"text":"newer copy","pinned":false,"date":722000000}]
        """
        try legacy.data(using: .utf8)!.write(to: file)
        let s = store()
        XCTAssertEqual(texts(s), ["second pin", "first pin", "older copy", "newer copy"])
        XCTAssertEqual(s.pinnedCount, 2)
        XCTAssertEqual(s.items[0].date, Date(timeIntervalSinceReferenceDate: 720000000))
        // The saved pinned order survives later changes.
        s.add("brand new")
        XCTAssertEqual(pinnedTexts(store()), ["second pin", "first pin"])
        s.movePinned(from: 1, to: 0)
        XCTAssertEqual(pinnedTexts(store()), ["first pin", "second pin"])
    }

    func testLegacyFileWithACopySavedAboveThePinnedOnesIsGroupedWithoutLosingAnything() throws {
        let legacy = """
        [{"text":"copy saved on top","pinned":false,"date":722000000},
         {"text":"pin one","pinned":true,"date":720000000},
         {"text":"pin two","pinned":true,"date":719000000}]
        """
        try legacy.data(using: .utf8)!.write(to: file)
        let s = store()
        XCTAssertEqual(texts(s), ["pin one", "pin two", "copy saved on top"])
    }

    func testMissingFileStartsEmpty() {
        XCTAssertTrue(store().items.isEmpty)
    }

    // MARK: What is kept, and for how long

    func testRecentEntriesGoAfterAWeekAndPinnedOnesStay() {
        let s = seeded()
        XCTAssertFalse(s.dropExpired(now: Date().addingTimeInterval(ClipRules.unpinnedLife - 60)))
        XCTAssertEqual(s.items.count, 5)
        XCTAssertTrue(s.dropExpired(now: Date().addingTimeInterval(ClipRules.unpinnedLife + 60)))
        XCTAssertEqual(texts(s), ["a", "b", "c"])
        XCTAssertEqual(texts(store()), ["a", "b", "c"])
    }

    func testAnEntryUnpinnedAfterALongTimeGetsItsWeek() throws {
        try #"[{"text":"old pin","pinned":true,"date":700000000}]"#.data(using: .utf8)!.write(to: file)
        let s = store()
        s.togglePin(0)
        XCTAssertFalse(s.dropExpired())
        XCTAssertEqual(texts(store()), ["old pin"])
    }

    func testRecentEntriesStayOutOfBackupsAndPinnedOnesDoNot() throws {
        let s = seeded()
        let recent = dir.appendingPathComponent("clipboard-recent.json")
        for _ in 0..<2 {                                    // and again after the file is replaced
            XCTAssertEqual(try recent.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
            XCTAssertNotEqual(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
            s.add("another")
        }
        let saved = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(saved.contains("another"))
        XCTAssertFalse(saved.contains("recent-new"))
    }

    func testAnEarlierVersionsRecentEntriesMoveOutOfTheBackedUpFile() throws {
        let legacy = #"[{"text":"pin","pinned":true,"date":720000000},{"text":"old copy","pinned":false,"date":719000000}]"#
        try legacy.data(using: .utf8)!.write(to: file)
        XCTAssertEqual(texts(store()), ["pin", "old copy"])
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("old copy"))
        XCTAssertEqual(texts(store()), ["pin", "old copy"])
    }

    // MARK: Localization

    func testClipboardStringsAreTranslatedInAllNineLanguages() throws {
        let bundle = Bundle(for: ClipboardStoreTests.self)
        let keys = ["Swipe left on individual entries to pin, edit, or delete them.",
                    "Drag an entry by its handle to change the order.", "Move Up", "Move Down",
                    "Edit", "Edit Clip", "Save", "Cancel", "A clip can't be empty."]
        for lang in ["en", "de", "es", "fr", "it", "ja", "ko", "pt-BR", "zh-Hans"] {
            let path = try XCTUnwrap(bundle.path(forResource: lang, ofType: "lproj"), "missing \(lang)")
            let loc = try XCTUnwrap(Bundle(path: path))
            for key in keys {
                let value = loc.localizedString(forKey: key, value: "__missing__", table: nil)
                XCTAssertNotEqual(value, "__missing__", "\(lang): \(key)")
                if lang != "en" { XCTAssertNotEqual(value, key, "\(lang) not translated: \(key)") }
            }
        }
    }
}
