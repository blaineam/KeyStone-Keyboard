// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Fixed replacements for what was typed: proper capitalisation ("iphone" becomes "iPhone", "monday" becomes "Monday"),
/// contractions ("dont" becomes "don't") and the user's own text replacements. Keys are lowercase.
public struct ProperForms: Sendable {
    public private(set) var forms: [String: String] = [:]
    public init() {}

    /// Parses one entry per line: either the proper form on its own ("Wi-Fi", typed as "wifi") or "typed<TAB>replacement".
    /// Lines starting with "#" are comments.
    public init(text: String) {
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            if parts.count == 2 { add(typed: parts[0], replacement: parts[1]) } else { add(typed: Self.key(for: line), replacement: line) }
        }
    }

    /// What someone types for a proper form: lowercase letters and apostrophes only.
    public static func key(for form: String) -> String {
        String(form.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { ($0.isASCII && $0.isLetter) || $0 == "'" })
    }

    public mutating func add(typed: String, replacement: String) {
        let k = typed.lowercased()
        guard !k.isEmpty, !replacement.isEmpty, k != replacement else { return }
        forms[k] = replacement
    }

    public subscript(_ typed: String) -> String? { forms[typed.lowercased()] }

    /// Keys that are the same word as their replacement, just capitalised or punctuated ("wifi" for "Wi-Fi", but not "dont"
    /// for "don't"). These are real words the dictionary should know, so misspellings can be corrected to them.
    public var words: [String] { forms.compactMap { Self.key(for: $0.value) == $0.key ? $0.key : nil } }
}
