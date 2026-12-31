// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// What the clipboard history keeps, and for how long. Free of UIKit so it can be tested on its own.
///
/// iOS gives a keyboard no sign that a copy is a password: password managers clear the pasteboard after a while, but a copy
/// saved here would stay. So copies that look like a password or a sign-in code are left out. They still paste as usual.
public enum ClipRules {
    /// Entries that aren't pinned go after a week. Pinned ones stay until they are removed.
    public static let unpinnedLife: TimeInterval = 7 * 24 * 60 * 60

    public static func expired(date: Date, pinned: Bool, now: Date = Date()) -> Bool {
        !pinned && now.timeIntervalSince(date) > unpinnedLife
    }

    public static func looksSecret(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return isSignInCode(text) || isPassword(text)
    }

    /// 6 to 8 digits, on their own, split once by a space or hyphen ("123 456"), or behind a letter prefix ("G-123456").
    private static func isSignInCode(_ text: String) -> Bool {
        text.range(of: "^([A-Za-z]{1,3}-)?([0-9]{6,8}|[0-9]{3,4}[ -][0-9]{3,4})$", options: .regularExpression) != nil
    }

    private static func isPassword(_ text: String) -> Bool {
        let count = text.count
        guard count >= 8, count <= 256, text.unicodeScalars.allSatisfy({ $0.value > 32 && $0.value < 127 }) else { return false }
        for ordinary in ordinaryShapes where text.range(of: ordinary, options: [.regularExpression, .caseInsensitive]) != nil { return false }
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        guard has("[0-9]"), has("[A-Za-z]") else { return false }
        if has("[!$%^&*~|<>{}\\[\\]\\\\@#=+?]") { return true }              // letters, digits and a symbol no ordinary word has
        if has("[A-Z]"), has("[a-z]") { return count >= (has("[-_/]") ? 16 : 12) }    // "hubsyx-9zoqnu-Tijdev"
        return count >= 24 && !has("[-_/.]")                                          // keys and tokens
    }

    /// Addresses, links, file names and tags mix letters, digits and symbols too.
    private static let ordinaryShapes = [
        "^[a-z][a-z0-9+.-]*://",                                   // a link
        "^(mailto|tel|sms):",
        "^[^@\\s]+@[a-z0-9-]+(\\.[a-z0-9-]+)+$",                   // an email address
        "^[a-z0-9_-]+(\\.[a-z0-9_-]+)*\\.[a-z]{2,}([/?#:].*)?$",    // a web address without its scheme, or a file name
        "^[~.]?/",                                                 // a path
        "^[#@][a-z0-9_.]+$",                                       // a tag or a handle
        "^[$]?[0-9.,:/x+-]+[%a-z]{0,3}$",                          // an amount, date, time, size or phone number
    ]
}
