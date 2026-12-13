// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

public struct LexiconEntry: Sendable {
    public let word: String
    public let frequency: Double   // relative count, > 0
    public init(word: String, frequency: Double) { self.word = word; self.frequency = frequency }
}

/// Sorted word list with frequencies. Supports exact lookup, prefix completion, and first/last-letter
/// buckets for swipe decoding. Words may contain apostrophes ("don't"); swipe paths ignore them.
public final class Lexicon: @unchecked Sendable {
    public let entries: [LexiconEntry]               // sorted by word
    private let byEnds: [UInt16: [Int32]]            // first*256+last (ASCII letters)

    public init(entries: [LexiconEntry]) {
        let cleaned = entries.filter { !$0.word.isEmpty }.map { LexiconEntry(word: $0.word.lowercased(), frequency: max($0.frequency, 1)) }
        self.entries = cleaned.sorted { $0.word < $1.word }
        var map: [UInt16: [Int32]] = [:]
        for (i, e) in self.entries.enumerated() {
            let letters = e.word.utf8.filter { $0 >= 97 && $0 <= 122 }
            guard let f = letters.first, let l = letters.last else { continue }
            map[UInt16(f) << 8 | UInt16(l), default: []].append(Int32(i))
        }
        self.byEnds = map
    }

    /// Parses "word<TAB>frequency" lines.
    public convenience init(tsv: String, extraWords: [String] = [], extraFrequency: Double = 400_000) {
        var out: [LexiconEntry] = []
        out.reserveCapacity(60_000)
        for line in tsv.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\t")
            guard parts.count == 2, let f = Double(parts[1]) else { continue }
            out.append(LexiconEntry(word: String(parts[0]), frequency: f))
        }
        // Proper nouns the word list lacks, so they complete and misspellings correct to them.
        var have = Set(out.map { $0.word.lowercased() })
        for w in extraWords where w.utf8.count >= 2 && w.utf8.allSatisfy({ ($0 >= 97 && $0 <= 122) || $0 == 39 }) && have.insert(w).inserted {
            out.append(LexiconEntry(word: w, frequency: extraFrequency))
        }
        self.init(entries: out)
    }

    public var count: Int { entries.count }

    public func index(of word: String) -> Int? {
        let w = word.lowercased()
        var lo = 0, hi = entries.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if entries[mid].word == w { return mid }
            if entries[mid].word < w { lo = mid + 1 } else { hi = mid - 1 }
        }
        return nil
    }
    public func contains(_ word: String) -> Bool { index(of: word) != nil }
    public func frequency(of word: String) -> Double? { index(of: word).map { entries[$0].frequency } }

    private func lowerBound(_ prefix: String) -> Int {
        var lo = 0, hi = entries.count
        while lo < hi { let mid = (lo + hi) / 2; if entries[mid].word < prefix { lo = mid + 1 } else { hi = mid } }
        return lo
    }

    /// Total frequency of every word that starts with `prefix`, the prefix itself included. 0 when no word does.
    public func prefixWeight(_ prefix: String) -> Double {
        let p = prefix.lowercased()
        guard !p.isEmpty else { return 0 }
        var sum = 0.0, i = lowerBound(p)
        while i < entries.count, entries[i].word.hasPrefix(p) { sum += entries[i].frequency; i += 1 }
        return sum
    }

    /// Most frequent words starting with `prefix` (excluding the prefix itself).
    public func completions(prefix: String, limit: Int) -> [LexiconEntry] {
        let p = prefix.lowercased()
        guard !p.isEmpty else { return [] }
        var best: [LexiconEntry] = []
        var i = lowerBound(p)
        while i < entries.count, entries[i].word.hasPrefix(p) {
            let e = entries[i]; i += 1
            if e.word == p { continue }
            if best.count < limit { best.append(e); best.sort { $0.frequency > $1.frequency } }
            else if e.frequency > best[best.count - 1].frequency { best[best.count - 1] = e; best.sort { $0.frequency > $1.frequency } }
        }
        return best
    }

    func entryIndices(firstNear firsts: [Character], lastNear lasts: [Character]) -> [Int32] {
        var out: [Int32] = []
        for f in firsts { for l in lasts {
            if let v = byEnds[UInt16(f.asciiValue!) << 8 | UInt16(l.asciiValue!)] { out.append(contentsOf: v) }
        } }
        return out
    }

    func entriesWith(firstLetter f: UInt8) -> [Int32] {
        var out: [Int32] = []
        for l in UInt8(97)...UInt8(122) { if let v = byEnds[UInt16(f) << 8 | UInt16(l)] { out.append(contentsOf: v) } }
        return out
    }
}
