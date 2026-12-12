// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

enum KeyRole { case letter, function, accent }

struct KeyTheme {
    let id: String, name: String
    let style: UIUserInterfaceStyle?          // nil = follow the host app / system
    let background: UIColor?                  // nil = the system keyboard material
    let letter: UIColor, function: UIColor, text: UIColor, accent: UIColor
}

enum Theme {
    private static func hex(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static let builtIn: [KeyTheme] = [
        KeyTheme(id: "system", name: "System", style: nil, background: nil, letter: .white, function: hex(0xADB3BC), text: .label, accent: .systemBlue),
        KeyTheme(id: "graphite", name: "Graphite", style: .dark, background: hex(0x1C1C1E), letter: hex(0x3A3A3C), function: hex(0x2A2A2C), text: .white, accent: hex(0x0A84FF)),
        KeyTheme(id: "midnight", name: "Midnight", style: .dark, background: hex(0x0B1020), letter: hex(0x232F4F), function: hex(0x151D34), text: .white, accent: hex(0x4C8DFF)),
        KeyTheme(id: "ocean", name: "Ocean", style: .light, background: hex(0xD3EAF6), letter: .white, function: hex(0xA6CBE0), text: hex(0x0B3A52), accent: hex(0x0A84C6)),
        KeyTheme(id: "forest", name: "Forest", style: .dark, background: hex(0x0F1F18), letter: hex(0x25422F), function: hex(0x172F20), text: hex(0xE6F4EA), accent: hex(0x34C77B)),
        KeyTheme(id: "mint", name: "Mint", style: .light, background: hex(0xD7F0E8), letter: .white, function: hex(0xA4D6C5), text: hex(0x0E3B2E), accent: hex(0x14A37F)),
        KeyTheme(id: "rose", name: "Rose", style: .light, background: hex(0xF6DEE6), letter: .white, function: hex(0xE8B5C4), text: hex(0x4A1A2B), accent: hex(0xD6336C)),
        KeyTheme(id: "lavender", name: "Lavender", style: .light, background: hex(0xE6E1F5), letter: .white, function: hex(0xC7BEE8), text: hex(0x2B2350), accent: hex(0x7C5CFF)),
        KeyTheme(id: "contrast", name: "Contrast", style: .dark, background: .black, letter: .white, function: hex(0x3A3A3C), text: .black, accent: hex(0x00B3FF)),
    ]
    static var all: [KeyTheme] { builtIn }
    /// Free users always get the system theme, even if a paid theme was picked before.
    static var current: KeyTheme {
        let id = Settings.shared.themeID
        guard ProStore.cachedPro || id == "system" else { return builtIn[0] }
        if id == "custom", let c = Settings.shared.customTheme { return c.keyTheme }
        return builtIn.first { $0.id == id } ?? builtIn[0]
    }
    static var accent: UIColor { (ProStore.cachedPro ? Settings.shared.accentHex.map(CustomTheme.color) : nil) ?? current.accent }
    /// How see-through letter and function keys are (Pro only).
    static var keyAlpha: CGFloat { ProStore.cachedPro ? CGFloat(1 - min(max(Settings.shared.keyClear, 0), 0.7)) : 1 }

    static func fill(_ role: KeyRole, pressed: Bool, dark: Bool, twoTone: Bool) -> UIColor {
        let c = solidFill(role, pressed: pressed, dark: dark, twoTone: twoTone)
        return role == .accent || keyAlpha >= 1 ? c : c.withAlphaComponent(keyAlpha)
    }
    private static func solidFill(_ role: KeyRole, pressed: Bool, dark: Bool, twoTone: Bool) -> UIColor {
        let t = current
        if t.id == "system" {
            let letter = dark ? UIColor(white: 0.20, alpha: 1) : UIColor.white
            let function = dark ? UIColor(white: 0.11, alpha: 1) : UIColor(red: 0.68, green: 0.70, blue: 0.73, alpha: 1)
            let down = dark ? UIColor(white: 0.30, alpha: 1) : UIColor(white: 0.82, alpha: 1)
            switch role {
            case .accent: return pressed ? accent.withAlphaComponent(0.75) : accent
            case .letter: return pressed ? (twoTone ? function : down) : letter
            case .function: return pressed ? (twoTone ? letter : down) : (twoTone ? function : letter)
            }
        }
        switch role {
        case .accent: return pressed ? accent.withAlphaComponent(0.75) : accent
        case .letter: return pressed ? t.function : t.letter
        case .function: return pressed ? t.letter : (twoTone ? t.function : t.letter)
        }
    }
    static func text(_ role: KeyRole, dark: Bool) -> UIColor {
        let t = current
        if role == .accent { return .white }
        if t.id == "system" { return dark ? .white : .black }
        // Function keys sit on the darker fill; keep their glyphs readable on every theme.
        if role == .function, t.id == "contrast" { return .white }
        return t.text
    }
    static func popupFill(dark: Bool) -> UIColor {
        let t = current
        return t.id == "system" ? (dark ? UIColor(white: 0.20, alpha: 1) : .white) : t.letter
    }
    static func popupText(dark: Bool) -> UIColor { current.id == "system" ? (dark ? .white : .black) : current.text }
}


/// A theme the user designs themselves (KeyStone Pro). Four colours and a light/dark flag; the function-key colour is derived.
struct CustomTheme: Codable, Equatable {
    var background: UInt32, letter: UInt32, text: UInt32, accent: UInt32
    var dark: Bool

    static func color(_ v: UInt32) -> UIColor { UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    static func hex(_ c: UIColor) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (UInt32((r * 255).rounded()) << 16) | (UInt32((g * 255).rounded()) << 8) | UInt32((b * 255).rounded())
    }
    private func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, x: CGFloat = 0
        a.getRed(&ar, green: &ag, blue: &ab, alpha: &x); b.getRed(&br, green: &bg, blue: &bb, alpha: &x)
        return UIColor(red: ar + (br - ar) * t, green: ag + (bg - ag) * t, blue: ab + (bb - ab) * t, alpha: 1)
    }
    var keyTheme: KeyTheme {
        let l = Self.color(letter), bgc = Self.color(background)
        return KeyTheme(id: "custom", name: "Custom", style: dark ? .dark : .light, background: bgc, letter: l,
                        function: dark ? mix(l, .black, 0.35) : mix(l, bgc, 0.55), text: Self.color(text), accent: Self.color(accent))
    }
    static let starter = CustomTheme(background: 0x1B2236, letter: 0x34406A, text: 0xFFFFFF, accent: 0x4C8DFF, dark: true)
}
