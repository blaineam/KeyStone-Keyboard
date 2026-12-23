// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// How an emoji of a person is drawn. Unicode offers most of them three ways: 🤷 🤷‍♀️ 🤷‍♂️.
public enum EmojiGender: Int, Sendable, CaseIterable { case neutral = 0, woman = 1, man = 2 }

extension EmojiGender {
    /// Emoji that are the same idea in another gender but share no part of their code.
    private static let named: [String: (key: String, gender: EmojiGender)] = [
        "🧑": ("🧑", .neutral), "👩": ("🧑", .woman), "👨": ("🧑", .man),
        "🧒": ("🧒", .neutral), "👧": ("🧒", .woman), "👦": ("🧒", .man),
        "🧓": ("🧓", .neutral), "👵": ("🧓", .woman), "👴": ("🧓", .man),
        "🫅": ("🫅", .neutral), "👸": ("🫅", .woman), "🤴": ("🫅", .man),
        "🫄": ("🫄", .neutral), "🤰": ("🫄", .woman), "🫃": ("🫄", .man),
        "🧑‍🎄": ("🧑‍🎄", .neutral), "🤶": ("🧑‍🎄", .woman), "🎅": ("🧑‍🎄", .man),
        "💃": ("🕺", .woman), "🕺": ("🕺", .man),
    ]

    /// The family an emoji belongs to and which gender it is, or nil when it is not one person who could be drawn another way
    /// (couples, families, everything that is not a person). Skin tone makes no difference.
    static func split(_ emoji: String) -> (key: String, gender: EmojiGender)? {
        let bare = String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F && !(0x1F3FB...0x1F3FF).contains($0.value) }))
        if let n = named[bare] { return n }
        let parts = bare.unicodeScalars.split(separator: "\u{200D}").map { String(String.UnicodeScalarView($0)) }
        guard let first = parts.first else { return nil }
        if parts.count > 1, parts.contains("♀") || parts.contains("♂") {
            return (parts.filter { $0 != "♀" && $0 != "♂" }.joined(separator: "\u{200D}"), parts.contains("♀") ? .woman : .man)
        }
        // A person with a job, hair or an aid. Two people, or a person with a child, are a family and stay as they are.
        if parts.count == 2, let who = named[first], who.key == "🧑", !["👦", "👧", "🧒", "👶", "🤝"].contains(parts[1]) {
            return ("🧑\u{200D}\(parts[1])", who.gender)
        }
        return (bare, .neutral)
    }
}

extension EmojiIndex {
    /// The same emoji in every gender the picker has, keyed by family. Only families with a choice are kept.
    static func families(_ entries: [EmojiEntry]) -> [String: [EmojiGender: EmojiEntry]] {
        var all: [String: [EmojiGender: EmojiEntry]] = [:]
        for e in entries { if let s = EmojiGender.split(e.emoji), all[s.key]?[s.gender] == nil { all[s.key, default: [:]][s.gender] = e } }
        return all.filter { $0.value.count > 1 }
    }

    /// The family and gender of an emoji that comes in more than one gender; nil for every other emoji.
    public func gender(of emoji: String) -> (family: String, gender: EmojiGender)? {
        guard let s = EmojiGender.split(emoji), families[s.key] != nil else { return nil }
        return (s.key, s.gender)
    }

    /// `entry` in the gender wanted for its family. It stays as it is when that gender does not exist, or when the typed word
    /// itself names one: "queen" is 👸 and "grandpa" is 👴 whatever someone usually picks, while "shrug" or "dance" fit anyone.
    func suited(_ entry: EmojiEntry, word: String, wanted: (String) -> EmojiGender?) -> EmojiEntry {
        guard let own = gender(of: entry.emoji), let want = wanted(own.family), want != own.gender,
              let family = families[own.family], let other = family[want], !Self.anyone.contains(word) else { return entry }
        let carriers = family.filter { Self.carries($0.value, word) }.keys
        if carriers.count == 1, carriers.first != .neutral { return entry }
        return other
    }
    /// Words that ask for a person of no particular gender.
    private static let anyone: Set<String> = ["person", "people", "human"]
    private static func carries(_ e: EmojiEntry, _ word: String) -> Bool {
        e.keywords.contains(word) || e.name.lowercased().split(separator: " ").contains { $0 == word }
    }
}
