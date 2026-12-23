// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// What the keyboard learns from the user's own typing: how often each word is used, words the built-in list lacks, the
/// capitalisation the user gives a word, corrections they accepted or undid, which word they tend to type after another, and
/// which gender they pick for each emoji of a person.
/// Stored on device only. A new word counts as "known" after it has been typed twice.
public struct UserLexicon: Codable, Sendable, Equatable {
    public struct Casing: Codable, Sendable, Equatable { public var form: String; public var n: Int; public var lower: Int }
    public struct Habit: Codable, Sendable, Equatable { public var to: String; public var n: Int }

    public var counts: [String: Int] = [:]
    public var rejected: Set<String> = []          // "typed->replacement" pairs the user undid
    public var casing: [String: Casing] = [:]      // lowercase word -> how the user capitalises it
    public var accepted: [String: Habit] = [:]     // mistyped word -> the correction the user keeps accepting
    public var pairs: [String: [String: Int]] = [:] // previous word ("" = start of a sentence) -> next word -> times typed
    public var emojiGenders: [String: Habit] = [:] // emoji family -> the gender (raw value) the user picks for it
    public init() {}

    private enum CodingKeys: String, CodingKey { case counts, rejected, casing, accepted, pairs, emojiGenders }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        counts = try c.decodeIfPresent([String: Int].self, forKey: .counts) ?? [:]
        rejected = try c.decodeIfPresent(Set<String>.self, forKey: .rejected) ?? []
        casing = try c.decodeIfPresent([String: Casing].self, forKey: .casing) ?? [:]
        accepted = try c.decodeIfPresent([String: Habit].self, forKey: .accepted) ?? [:]
        pairs = try c.decodeIfPresent([String: [String: Int]].self, forKey: .pairs) ?? [:]
        emojiGenders = try c.decodeIfPresent([String: Habit].self, forKey: .emojiGenders) ?? [:]
    }

    static func learnable(_ w: String) -> Bool { w.count >= 2 && w.count <= 24 && w.allSatisfy { $0.isLetter || $0 == "'" } }

    public func knows(_ word: String) -> Bool { (counts[word.lowercased()] ?? 0) >= 2 }
    public func count(_ word: String) -> Int { counts[word.lowercased()] ?? 0 }

    public mutating func learn(_ word: String) {
        let w = word.lowercased()
        guard Self.learnable(w) else { return }
        counts[w, default: 0] += 1
        if counts.count > 12000 { counts = Self.top(counts, 9000) }
    }

    // MARK: Capitalisation

    /// Records how the user wrote a word by hand. A plain leading capital at the start of a sentence says nothing either way.
    public mutating func noteCase(of word: String, sentenceStart: Bool) {
        let w = word.lowercased()
        guard Self.learnable(w) else { return }
        if word == w {
            if var c = casing[w] { c.lower += 1; casing[w] = c }
            return
        }
        let onlyFirst = word == w.prefix(1).uppercased() + w.dropFirst()
        if onlyFirst, sentenceStart { return }
        if word == word.uppercased(), word.count > 3 { return }          // shouting, not a spelling
        if var c = casing[w] {
            if c.form == word { c.n += 1 } else if c.n <= 1 { c = Casing(form: word, n: 1, lower: c.lower) } else { c.n -= 1 }
            casing[w] = c
        } else {
            casing[w] = Casing(form: word, n: 1, lower: 0)
            if casing.count > 2000 { casing = casing.filter { $0.value.n >= 2 } }
        }
    }
    /// The capitalised form the user consistently gives a word. Ordinary dictionary words need more evidence (`strict`).
    public func preferredForm(for word: String, strict: Bool) -> String? {
        guard let c = casing[word.lowercased()] else { return nil }
        return c.n >= (strict ? 3 : 2) && c.n > c.lower * (strict ? 3 : 1) ? c.form : nil
    }

    // MARK: Corrections

    public mutating func reject(typed: String, replacement: String) {
        let t = typed.lowercased()
        rejected.insert("\(t)->\(replacement.lowercased())")
        if accepted[t]?.to == replacement.lowercased() { accepted[t] = nil }
        if casing[t]?.form == replacement { casing[t] = nil }
        learn(typed); learn(typed)          // undoing a correction teaches the typed word
    }
    public func isRejected(typed: String, replacement: String) -> Bool {
        rejected.contains("\(typed.lowercased())->\(replacement.lowercased())")
    }
    /// The user let `typed` become `replacement` (or chose it from the bar).
    public mutating func accept(typed: String, replacement: String) {
        let t = typed.lowercased(), r = replacement.lowercased()
        guard Self.learnable(t), t != r, r.count <= 24 else { return }
        if var h = accepted[t] {
            if h.to == r { h.n = min(h.n + 1, 1000) } else if h.n <= 1 { h = Habit(to: r, n: 1) } else { h.n -= 1 }
            accepted[t] = h
        } else {
            accepted[t] = Habit(to: r, n: 1)
            if accepted.count > 2000 { accepted = accepted.filter { $0.value.n >= 2 } }
        }
    }
    /// The correction the user has accepted for this slip at least twice.
    public func habit(for typed: String) -> String? {
        guard let h = accepted[typed.lowercased()], h.n >= 2 else { return nil }
        return h.to
    }

    // MARK: Emoji

    /// The user picked this gender of an emoji from the menu, the search or a shortcode. One pick is enough to go by. Someone who has
    /// settled on one keeps it through a stray pick or two of another, and three in a row always change it.
    public mutating func notePick(family: String, gender: EmojiGender) {
        let g = String(gender.rawValue)
        guard var h = emojiGenders[family] else { emojiGenders[family] = Habit(to: g, n: 1); return }
        if h.to == g { h.n = min(h.n + 1, 3) } else if h.n <= 1 { h = Habit(to: g, n: 1) } else { h.n -= 1 }
        emojiGenders[family] = h
    }
    /// The gender the user goes by for this emoji, or nil when they have not picked it yet.
    public func pickedGender(family: String) -> EmojiGender? {
        emojiGenders[family].flatMap { Int($0.to) }.flatMap(EmojiGender.init(rawValue:))
    }

    // MARK: Next words

    public mutating func notePair(previous: String, next: String) {
        let p = previous.lowercased(), n = next.lowercased()
        guard p.isEmpty || Self.learnable(p) || p == "a" || p == "i", Self.learnable(n) || n == "a" || n == "i" else { return }
        var m = pairs[p] ?? [:]
        m[n, default: 0] += 1
        if m.count > 24 { m = Self.top(m, 12) }
        pairs[p] = m
        if pairs.count > 3000 {
            let keep = pairs.sorted { $0.value.values.reduce(0, +) > $1.value.values.reduce(0, +) }.prefix(2400)
            pairs = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }
    /// Words the user has typed after `previous` at least twice, most used first.
    public func next(after previous: String) -> [String] {
        (pairs[previous.lowercased()] ?? [:]).filter { $0.value >= 2 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    private static func top(_ m: [String: Int], _ n: Int) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: m.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(n).map { ($0.key, $0.value) })
    }

    public static func load(from url: URL) -> UserLexicon {
        (try? JSONDecoder().decode(UserLexicon.self, from: Data(contentsOf: url))) ?? UserLexicon()
    }
    public func save(to url: URL) {
        try? JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
