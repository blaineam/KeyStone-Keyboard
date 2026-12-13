// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

/// Keyboard settings. Stored in the extension's own defaults so nothing needs Full Access.
final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard
    var onChange: (() -> Void)?

    enum NumberRow: Int { case swipe = 0, always = 1, off = 2 }

    private init() {
        d.register(defaults: [
            "twoTone": true, "haptics": true, "keyClick": true, "autoCap": true, "autocorrect": true,
            "suggestions": true, "emojiSwaps": true, "swipeTyping": true, "doubleSpacePeriod": true,
            "numberRowMode": 0, "clipboardAuto": true, "toolAI": true, "toolGIF": true, "toolEmoji": true, "toolClipboard": true, "toolSettings": true, "toolUndoRedo": true, "emojiKey": true, "numberRowVisible": false, "developerPage": false,
        ])
    }
    private func b(_ k: String) -> Bool { d.bool(forKey: k) }
    private func set(_ k: String, _ v: Bool) { d.set(v, forKey: k); onChange?() }

    var themeID: String { get { d.string(forKey: "theme") ?? "system" } set { d.set(newValue, forKey: "theme"); onChange?() } }
    var customTheme: CustomTheme? {
        get { d.data(forKey: "customTheme").flatMap { try? JSONDecoder().decode(CustomTheme.self, from: $0) } }
        set { d.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "customTheme"); onChange?() }
    }
    /// Optional accent colour used by the emoji menu, swipe trail, return key and highlights. nil follows the theme.
    var accentHex: UInt32? {
        get { d.object(forKey: "accentHex") == nil ? nil : UInt32(truncatingIfNeeded: d.integer(forKey: "accentHex")) }
        set { if let v = newValue { d.set(Int(v), forKey: "accentHex") } else { d.removeObject(forKey: "accentHex") }; onChange?() }
    }
    /// 0 = solid keys, up to 0.7 = mostly see-through (KeyStone Pro).
    var keyClear: Double { get { d.double(forKey: "keyClear") } set { d.set(newValue, forKey: "keyClear"); onChange?() } }
    var scoreEnabled: Bool { get { d.object(forKey: "scoreEnabled") == nil ? true : d.bool(forKey: "scoreEnabled") } set { d.set(newValue, forKey: "scoreEnabled") } }
    var typingScore: TypingScore {
        get { d.data(forKey: "typingScore").flatMap { try? JSONDecoder().decode(TypingScore.self, from: $0) } ?? TypingScore() }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "typingScore") }
    }
    var clipboardAuto: Bool { get { b("clipboardAuto") } set { set("clipboardAuto", newValue) } }
    var toolAI: Bool { get { b("toolAI") } set { set("toolAI", newValue) } }
    var toolGIF: Bool { get { b("toolGIF") } set { set("toolGIF", newValue) } }
    var toolEmoji: Bool { get { b("toolEmoji") } set { set("toolEmoji", newValue) } }
    var toolClipboard: Bool { get { b("toolClipboard") } set { set("toolClipboard", newValue) } }
    var toolSettings: Bool { get { b("toolSettings") } set { set("toolSettings", newValue) } }
    var toolUndoRedo: Bool { get { b("toolUndoRedo") } set { set("toolUndoRedo", newValue) } }
    var emojiKey: Bool { get { b("emojiKey") } set { set("emojiKey", newValue) } }
    /// Test switch: builds the keyboard without the helper views, system-container edits and extra gestures (applies next time it opens).
    var minimalMode: Bool { get { b("minimalMode") } set { set("minimalMode", newValue) } }
    /// Test switch: holds the display at its top refresh rate while the keyboard is open.
    var fullRate: Bool { get { b("fullRate") } set { set("fullRate", newValue) } }
    /// Test switch: use the system's default keyboard view instead of KeyStone's own UIInputView (applies next time it opens).
    var plainView: Bool { get { b("plainView") } set { set("plainView", newValue) } }
    /// Test switch: replaces the whole keyboard with a bare letter grid to tell whether touches are lost by the extension itself.
    var bareMode: Bool { get { b("bareMode") } set { set("bareMode", newValue) } }
    /// Test switch: the full keyboard UI, but letters, space and delete go straight to the text field with no suggestions,
    /// autocorrect, text reads or scoring.
    var directInsert: Bool { get { b("directInsert") } set { set("directInsert", newValue) } }
    var twoTone: Bool { get { b("twoTone") } set { set("twoTone", newValue) } }
    var haptics: Bool { get { b("haptics") } set { set("haptics", newValue) } }
    var keyClick: Bool { get { b("keyClick") } set { set("keyClick", newValue) } }
    var autoCap: Bool { get { b("autoCap") } set { set("autoCap", newValue) } }
    var autocorrect: Bool { get { b("autocorrect") } set { set("autocorrect", newValue) } }
    var suggestions: Bool { get { b("suggestions") } set { set("suggestions", newValue) } }
    var emojiSwaps: Bool { get { b("emojiSwaps") } set { set("emojiSwaps", newValue) } }
    var swipeTyping: Bool { get { b("swipeTyping") } set { set("swipeTyping", newValue) } }
    var doubleSpacePeriod: Bool { get { b("doubleSpacePeriod") } set { set("doubleSpacePeriod", newValue) } }
    var developerPage: Bool { get { b("developerPage") } set { set("developerPage", newValue) } }
    var numberRowMode: NumberRow {
        get { NumberRow(rawValue: d.integer(forKey: "numberRowMode")) ?? .swipe }
        set { d.set(newValue.rawValue, forKey: "numberRowMode"); onChange?() }
    }
    /// Remembered between sessions when the mode is "swipe": 0 hidden, 1 digits replace the toolbar, 2 digits as a row under the toolbar.
    var numberRowLevel: Int {
        get { d.object(forKey: "numberRowLevel") == nil ? (b("numberRowVisible") ? 2 : 0) : d.integer(forKey: "numberRowLevel") }
        set { d.set(min(max(newValue, 0), 2), forKey: "numberRowLevel") }
    }
    var showsNumberRow: Bool {
        switch numberRowMode { case .always: return true; case .off: return false; case .swipe: return numberRowLevel == 2 }
    }
    /// Level 1: the digits take over the toolbar space.
    var digitsInBar: Bool { numberRowMode == .swipe && numberRowLevel == 1 }

    // Third-party consent (per device, remembered once accepted).
    var klipyAccepted: Bool { get { b("klipyAccepted") } set { d.set(newValue, forKey: "klipyAccepted") } }
    /// Recently copied GIFs (addresses only), newest first.
    var recentGifs: [GifItem] {
        get { d.data(forKey: "recentGifs").flatMap { try? JSONDecoder().decode([GifItem].self, from: $0) } ?? [] }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "recentGifs") }
    }
    var recentEmoji: [String] {
        get { d.stringArray(forKey: "recentEmoji") ?? [] }
        set { d.set(Array(newValue.prefix(32)), forKey: "recentEmoji") }
    }
}
