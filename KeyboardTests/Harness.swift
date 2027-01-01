// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import UIKit
import KeyStoneCore

/// A text field the keyboard can type into, held in memory. Stands in for the host app's field.
final class FakeProxy: NSObject, UITextDocumentProxy {
    var before = "", after = ""
    var text: String { before + after }

    var documentContextBeforeInput: String? { before }
    var documentContextAfterInput: String? { after }
    var selectedText: String? { nil }
    var documentInputMode: UITextInputMode? { nil }
    var documentIdentifier = UUID()
    func adjustTextPosition(byCharacterOffset offset: Int) {
        if offset < 0 { let n = min(-offset, before.count); after = String(before.suffix(n)) + after; before = String(before.dropLast(n)) }
        else { let n = min(offset, after.count); before += String(after.prefix(n)); after = String(after.dropFirst(n)) }
    }
    func setMarkedText(_ markedText: String, selectedRange: NSRange) {}
    func unmarkText() {}
    var hasText: Bool { !text.isEmpty }
    func insertText(_ text: String) { before += text }
    func deleteBackward() { if !before.isEmpty { before.removeLast() } }

    var keyboardType: UIKeyboardType = .default
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var autocorrectionType: UITextAutocorrectionType = .default
    var keyboardAppearance: UIKeyboardAppearance = .default
    var returnKeyType: UIReturnKeyType = .default
    var isSecureTextEntry = false
    var textContentType: UITextContentType! = nil
}

final class TestKeyboard: KeyboardViewController {
    let fake = FakeProxy()
    override var textDocumentProxy: UITextDocumentProxy { fake }
}

/// Builds a keyboard at iPhone size and drives it with the same touch calls the system makes, at made-up times.
@MainActor
class KeyboardTestCase: XCTestCase {
    var kb: TestKeyboard!
    var window: UIWindow!
    /// Touch times, on the same clock the system stamps real touches with.
    var clock = ProcessInfo.processInfo.systemUptime
    private var nextTouch = 0

    /// Settings every test starts from. Haptics and clicks are off: there is no device to play them.
    static let defaults: [String: Any] = [
        "haptics": false, "keyClick": false, "autoCap": true, "autocorrect": true, "suggestions": true, "nextWord": true,
        "emojiSwaps": true, "swipeTyping": true, "doubleSpacePeriod": true, "numberRowMode": 2, "numberRowVisible": false,
        "numberRowLevel": 0, "developerPage": false, "emojiKey": true, "twoTone": true, "theme": "system",
    ]

    override func setUp() async throws {
        for (k, v) in Self.defaults { UserDefaults.standard.set(v, forKey: k) }
        KeyboardViewController.resourceBundle = Bundle(for: KeyboardTestCase.self)
        try? FileManager.default.removeItem(at: KeyboardViewController.defaultUserLexiconURL)
        kb = TestKeyboard()
        configure(kb.fake)
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = UIViewController()
        window.isHidden = false
        kb.view.frame = CGRect(x: 0, y: 500, width: 402, height: 300)
        window.addSubview(kb.view)
        kb.beginAppearanceTransition(true, animated: false); kb.endAppearanceTransition()
        layout()
        for _ in 0..<200 where !kb.engineReady { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(kb.engineReady, "the word lists did not load")
        layout()
    }
    override func tearDown() async throws { kb.view.removeFromSuperview(); kb = nil; window.isHidden = true; window = nil }

    /// Override to set up the field before the keyboard appears (its type, capitalisation and so on).
    func configure(_ field: FakeProxy) {}

    var text: String { kb.fake.text }
    func layout() { kb.view.setNeedsLayout(); kb.view.layoutIfNeeded(); kb.grid.layoutIfNeeded() }

    func key(_ label: String) -> KeyView? {
        for row in kb.grid.rows { for k in row.keys {
            switch (label, k.spec.kind) {
            case ("space", .space), ("return", .returnKey), ("shift", .shift), ("delete", .delete), ("emoji", .emoji): return k
            case ("123", .page(.numbers)), ("ABC", .page(.letters)), ("#+=", .page(.symbols)): return k
            case (_, .char) where k.text.lowercased() == label.lowercased(): return k
            default: continue
            }
        } }
        return nil
    }
    func centre(_ label: String, file: StaticString = #filePath, line: UInt = #line) -> CGPoint {
        layout()
        guard let k = key(label) else { XCTFail("no key \(label)", file: file, line: line); return .zero }
        return CGPoint(x: k.frame.midX, y: k.frame.midY)
    }

    // Touches. Each returns the touch's id so a test can overlap fingers.
    @discardableResult func down(_ label: String, dx: CGFloat = 0, dy: CGFloat = 0, file: StaticString = #filePath, line: UInt = #line) -> Int {
        let c = centre(label, file: file, line: line)
        return down(at: CGPoint(x: c.x + dx, y: c.y + dy))
    }
    @discardableResult func down(at p: CGPoint) -> Int {
        nextTouch += 1; clock += 0.03
        kb.grid.touchDown(nextTouch, at: p, time: clock, event: nil)
        return nextTouch
    }
    func move(_ id: Int, to p: CGPoint, after dt: TimeInterval = 0.016) { clock += dt; kb.grid.touchMoved(id, to: p, time: clock) }
    func up(_ id: Int, after dt: TimeInterval = 0.05) { clock += dt; kb.grid.touchUp(id, time: clock) }

    func tap(_ label: String, dx: CGFloat = 0, dy: CGFloat = 0, file: StaticString = #filePath, line: UInt = #line) {
        up(down(label, dx: dx, dy: dy, file: file, line: line))
    }
    /// Types text one tap at a time. A space taps the space bar; capitals are not handled here (use shift).
    func type(_ s: String, file: StaticString = #filePath, line: UInt = #line) {
        for ch in s { tap(ch == " " ? "space" : String(ch), file: file, line: line) }
    }
    /// Lets queued main-thread work (suggestions, long-press timers) run for a moment of real time.
    func wait(_ seconds: Double) async { try? await Task.sleep(for: .milliseconds(Int(seconds * 1000))); clock = max(clock, ProcessInfo.processInfo.systemUptime) }
}
