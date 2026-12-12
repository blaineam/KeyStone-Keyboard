// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Developer-mode bracket/quote pairing, expressed as pure edits so it is testable without a host app.
public enum PairEdit: Equatable, Sendable {
    case insert(String, cursorBack: Int)   // insert text then move cursor left by cursorBack
    case stepOver                           // user typed the closer that is already there
    case deletePair                         // backspace between an empty pair
    case plain(String)
}

public enum PairedInsertion {
    static let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'", "`": "`"]
    static let closers: Set<Character> = [")", "]", "}", "\"", "'", "`"]

    /// `before` / `after` are the text on each side of the cursor (from documentContextBefore/AfterInput).
    public static func edit(typing ch: Character, before: String, after: String) -> PairEdit {
        if closers.contains(ch), after.first == ch { return .stepOver }
        if let closer = pairs[ch] {
            // Do not auto-pair an apostrophe inside a word (don't, it's) or a quote that would close.
            if (ch == "'" || ch == "\""), let prev = before.last, prev.isLetter || prev.isNumber { return .plain(String(ch)) }
            if ch == closer, before.last == ch { return .plain(String(ch)) }
            return .insert("\(ch)\(closer)", cursorBack: 1)
        }
        return .plain(String(ch))
    }

    public static func backspace(before: String, after: String) -> PairEdit? {
        guard let b = before.last, let a = after.first, pairs[b] == a else { return nil }
        return .deletePair
    }
}
