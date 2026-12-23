// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

public struct EmojiEntry: Sendable, Equatable {
    public let emoji: String
    public let category: String
    public let name: String
    public let keywords: [String]
    public let hasSkinTones: Bool
}

/// Emoji with CLDR names and keywords. Powers the picker, "type a word, get an emoji" suggestions,
/// and ":shortcode" completion. Built from a TSV so another language is just another file.
public final class EmojiIndex: @unchecked Sendable {
    public let entries: [EmojiEntry]
    public let categories: [String]
    private let byKeyword: [String: [Int32]]
    let families: [String: [EmojiGender: EmojiEntry]]

    public init(tsv: String) {
        var list: [EmojiEntry] = []
        var cats: [String] = []
        for line in tsv.split(separator: "\n", omittingEmptySubsequences: true) {
            let p = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard p.count >= 5 else { continue }
            let kws = p[3].split(separator: "|").map { $0.lowercased() }
            list.append(EmojiEntry(emoji: String(p[0]), category: String(p[1]), name: String(p[2]), keywords: kws, hasSkinTones: p[4] == "1"))
            if !cats.contains(String(p[1])) { cats.append(String(p[1])) }
        }
        entries = list; categories = cats
        var map: [String: [Int32]] = [:]
        for (i, e) in list.enumerated() {
            var seen = Set<String>()
            for k in e.keywords + e.name.lowercased().split(separator: " ").map(String.init) where seen.insert(k).inserted {
                map[k, default: []].append(Int32(i))
            }
        }
        byKeyword = map
        families = Self.families(list)
    }

    public func entries(in category: String) -> [EmojiEntry] { entries.filter { $0.category == category } }

    /// Emoji whose keyword exactly matches the typed word, best first. Names and early keywords rank higher.
    public func suggest(forWord word: String, limit: Int = 3) -> [EmojiEntry] {
        let w = word.lowercased()
        guard w.count >= 3, let hits = byKeyword[w] else { return [] }
        func rank(_ e: EmojiEntry, _ i: Int32) -> (Int, Int32) {
            if e.name.lowercased() == w { return (0, i) }
            if let k = e.keywords.firstIndex(of: w) { return (1 + min(k, 8), i) }
            return (10, i)
        }
        return hits.map { (entries[Int($0)], $0) }.sorted { rank($0.0, $0.1) < rank($1.0, $1.1) }.prefix(limit).map { $0.0 }
    }

    /// Prefix search over names and keywords, for ":smi" shortcodes and picker search.
    public func search(prefix: String, limit: Int = 24) -> [EmojiEntry] {
        let q = prefix.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        guard !q.isEmpty else { return [] }
        var scored: [(Int, Int)] = []
        for (i, e) in entries.enumerated() {
            let name = e.name.lowercased()
            if name == q { scored.append((0, i)) }
            else if name.hasPrefix(q) { scored.append((1, i)) }
            else if e.keywords.contains(where: { $0 == q }) { scored.append((2, i)) }
            else if e.keywords.contains(where: { $0.hasPrefix(q) }) || name.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { scored.append((3, i)) }
        }
        return scored.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.prefix(limit).map { entries[$0.1] }
    }

    /// Skin-tone variants for single-codepoint emoji (the safe case for inserting a modifier).
    public static func toneVariants(of emoji: String) -> [String] {
        let scalars = Array(emoji.unicodeScalars.filter { $0.value != 0xFE0F })
        guard scalars.count == 1 else { return [] }
        return (0x1F3FB...0x1F3FF).map { String(String.UnicodeScalarView([scalars[0], Unicode.Scalar($0)!])) }
    }
}
