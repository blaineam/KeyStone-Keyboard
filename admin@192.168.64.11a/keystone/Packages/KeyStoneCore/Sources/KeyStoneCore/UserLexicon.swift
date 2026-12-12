// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Words the user types that the built-in lexicon lacks, plus corrections the user rejected.
/// Stored on device only. A word counts as "known" after it has been typed twice.
public struct UserLexicon: Codable, Sendable, Equatable {
    public var counts: [String: Int] = [:]
    public var rejected: Set<String> = []     // "typed->replacement" pairs the user undid
    public init() {}

    public func knows(_ word: String) -> Bool { (counts[word.lowercased()] ?? 0) >= 2 }
    public func count(_ word: String) -> Int { counts[word.lowercased()] ?? 0 }

    public mutating func learn(_ word: String) {
        let w = word.lowercased()
        guard w.count >= 2, w.count <= 24, w.allSatisfy({ $0.isLetter || $0 == "'" }) else { return }
        counts[w, default: 0] += 1
        if counts.count > 5000 { trim() }
    }
    public mutating func reject(typed: String, replacement: String) {
        rejected.insert("\(typed.lowercased())->\(replacement.lowercased())")
        learn(typed); learn(typed)          // undoing a correction teaches the typed word
    }
    public func isRejected(typed: String, replacement: String) -> Bool {
        rejected.contains("\(typed.lowercased())->\(replacement.lowercased())")
    }
    private mutating func trim() {
        let keep = counts.sorted { $0.value > $1.value }.prefix(4000)
        counts = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    public static func load(from url: URL) -> UserLexicon {
        (try? JSONDecoder().decode(UserLexicon.self, from: Data(contentsOf: url))) ?? UserLexicon()
    }
    public func save(to url: URL) {
        try? JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
