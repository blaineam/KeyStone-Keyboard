// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// A simulated typist, for measuring the typing model instead of guessing at it. Each letter is a tap that lands a little off its
/// key (a normal spread around the key's centre), the taps go through the same decisions the keyboard makes (which key a tap
/// belongs to, the ambiguous-edge rule, autocorrect at the space), and the result is compared with what was meant.
/// The same seed gives the same taps, so two tunings are compared on identical input.
public struct TypingSimulator {
    public struct Config: Sendable {
        /// Spread of where a finger lands: in key widths across, and in row heights up and down.
        public var sigmaX = 0.26, sigmaY = 0.20
        /// How far below the key's centre fingers land on average, in row heights.
        public var biasY = 0.0
        /// How often a finger goes for the key beside the one it wanted and lands squarely on it (a slip, not a near miss).
        public var slip = 0.0
        public var neighbourPick = true
        /// The number row shows above the letters: a tap that goes too high types a digit, as on the keyboard.
        public var numberRow = false
        /// Give a tap near the number row's lower edge to the letter below it (and the reverse), when the word says so.
        public var verticalPick = true
        public var autocorrect = true
        public var seed: UInt64 = 42
        public init() {}
    }
    public struct Report: Sendable, CustomStringConvertible {
        public var words = 0
        public var wrong = 0            // word errors left after the keyboard's help
        public var rawWrong = 0         // word errors with no help at all (same taps)
        public var samples: [String] = []
        public var errorRate: Double { Double(wrong) / Double(max(words, 1)) }
        public var rawErrorRate: Double { Double(rawWrong) / Double(max(words, 1)) }
        public var description: String {
            String(format: "%d words: %.2f%% wrong after help, %.2f%% with none", words, errorRate * 100, rawErrorRate * 100)
        }
    }

    struct Random {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
        mutating func normal() -> Double { sqrt(-2 * log(max(unit(), 1e-12))) * cos(2 * .pi * unit()) }
    }

    enum Hit: Equatable { case letter(Character, row: Int, index: Int), space, other }

    /// The key under a point, the way the key grid decides it: row by y, then key by x, edges owned by the outer keys.
    static func key(at p: TouchPoint) -> Hit {
        let row = min(max(Int(p.y.rounded(.down)), 0), 3)
        if row == 3 { return p.x >= 2.3 && p.x < 7.9 ? .space : .other }
        let r = KeyGeometry.rows[row], letters = Array(r.letters)
        if row == 2, p.x < 1.5 || p.x >= 8.5 { return .other }            // shift, delete
        let i = min(max(Int((p.x - r.xOffset).rounded(.down)), 0), letters.count - 1)
        return .letter(letters[i], row: row, index: i)
    }

    /// The neighbouring letter when the tap is inside the ambiguous zone at the side of a key, and how near the border it is.
    static func neighbour(of hit: Hit, at p: TouchPoint, zone: Double) -> (Character, Double)? {
        guard case .letter(_, let row, let i) = hit else { return nil }
        let r = KeyGeometry.rows[row], letters = Array(r.letters)
        let dl = p.x - (r.xOffset + Double(i)), dr = 1 - dl
        let j = dl < dr ? i - 1 : i + 1, d = min(dl, dr)
        guard d < zone, d >= 0, letters.indices.contains(j) else { return nil }
        return (letters[j], 1 - d / zone)
    }

    public let engine: SuggestionEngine
    public init(engine: SuggestionEngine) { self.engine = engine }

    /// Types each sentence (lowercase words of a-z) and reports how many words came out wrong.
    public func run(sentences: [[String]], config: Config = Config(), keepSamples: Int = 0) -> Report {
        var rng = Random(state: config.seed)
        var report = Report()
        let yOff = config.numberRow ? 1.0 : 0.0
        for sentence in sentences {
            var out: [String] = [], raw: [String] = []
            var token = "", touches: [TouchPoint] = [], rawToken = ""
            var previous: String?
            func commit() {
                if !rawToken.isEmpty { raw.append(rawToken); rawToken = "" }
                guard !token.isEmpty else { return }
                var word = token
                if token.contains(where: \.isNumber) {          // the keyboard's own fix for a finger one row too high
                    if config.autocorrect, let fix = engine.numberRowSlip(for: token) { word = fix.lowercased() }
                } else if config.autocorrect, let fix = engine.suggest(for: token, emojiSwaps: false, after: previous, touches: touches).autocorrect { word = fix.lowercased() }
                out.append(contentsOf: word.split(separator: " ").map(String.init))
                previous = out.last
                token = ""; touches = []
            }
            func tap(_ pIn: TouchPoint) {
                var p = pIn
                if config.numberRow {
                    // Row 0 is the digit row; the letters and space bar are one row lower than in the plain layout.
                    if p.y < 1 {
                        let digit = Array("1234567890")[min(max(Int(p.x.rounded(.down)), 0), 9)]
                        let border = 1 - p.y
                        if config.verticalPick, border < engine.tuning.digitZone,
                           engine.prefersLetterBelowDigit(run: token, afterNumber: false, digit: digit, nearness: 1 - border / engine.tuning.digitZone),
                           let below = SuggestionEngine.letterBelowDigit[digit] {
                            rawToken.append(digit); token.append(below); touches.append(TouchPoint(x: p.x, y: max(p.y + 0.1, 0.1))); return
                        }
                        rawToken.append(digit); token.append(digit); touches.append(p); return
                    }
                    p = TouchPoint(x: p.x, y: p.y - 1)
                }
                let hit = Self.key(at: p)
                switch hit {
                case .letter(let ch, _, _):
                    rawToken.append(ch)
                    var typed = ch
                    if config.neighbourPick, let (nb, nearness) = Self.neighbour(of: hit, at: p, zone: engine.tuning.neighbourZone),
                       engine.prefersNeighbour(prefix: token, touched: ch, neighbour: nb, nearness: nearness) { typed = nb }
                    token.append(typed); touches.append(p)
                case .space: commit()
                case .other: break          // shift, delete, 123, return: the letter is simply lost
                }
            }
            for (n, word) in sentence.enumerated() {
                for ch in word {
                    guard var c = KeyGeometry.centers[ch] else { continue }
                    if config.slip > 0, rng.unit() < config.slip, case .letter(_, let row, let i) = Self.key(at: TouchPoint(x: c.x, y: c.y)) {
                        let letters = Array(KeyGeometry.rows[row].letters), j = rng.unit() < 0.5 ? i - 1 : i + 1
                        if letters.indices.contains(j), let n = KeyGeometry.centers[letters[j]] { c = n }
                    }
                    tap(TouchPoint(x: c.x + rng.normal() * config.sigmaX, y: c.y + yOff + config.biasY + rng.normal() * config.sigmaY))
                }
                if n < sentence.count - 1 { tap(TouchPoint(x: 5.1 + rng.normal() * config.sigmaX * 2, y: 3.5 + yOff + config.biasY + rng.normal() * config.sigmaY)) }
            }
            commit()
            report.words += sentence.count
            let e = Self.wordErrors(sentence, out)
            report.wrong += e
            report.rawWrong += Self.wordErrors(sentence, raw)
            if e > 0, report.samples.count < keepSamples {
                report.samples.append("meant: \(sentence.joined(separator: " "))\n  raw: \(raw.joined(separator: " "))\n  got: \(out.joined(separator: " "))")
            }
        }
        return report
    }

    /// Word-level edit distance: how many words would have to be fixed by hand.
    static func wordErrors(_ a: [String], _ b: [String]) -> Int {
        var prev = Array(0...b.count)
        for i in 0..<a.count {
            var cur = [i + 1] + [Int](repeating: 0, count: b.count)
            for j in 0..<b.count { cur[j + 1] = min(prev[j] + (a[i] == b[j] ? 0 : 1), prev[j + 1] + 1, cur[j] + 1) }
            prev = cur
        }
        return prev[b.count]
    }

    /// Sentences in the shape of real writing: words drawn by how common they are, and often the word that usually follows
    /// the previous one. Only plain a-z words are used.
    public static func sentences(lexicon: Lexicon, nextWords: NextWords, count: Int, seed: UInt64 = 7) -> [[String]] {
        var rng = Random(state: seed)
        let plain = lexicon.entries.filter { $0.word.utf8.allSatisfy { $0 >= 97 && $0 <= 122 } && ($0.word.count > 1 || $0.word == "a" || $0.word == "i") }
        var cumulative: [Double] = []; var total = 0.0
        for e in plain { total += e.frequency; cumulative.append(total) }
        func draw() -> String {
            let x = rng.unit() * total
            var lo = 0, hi = cumulative.count - 1
            while lo < hi { let mid = (lo + hi) / 2; if cumulative[mid] < x { lo = mid + 1 } else { hi = mid } }
            return plain[lo].word
        }
        var out: [[String]] = []
        for _ in 0..<count {
            var s: [String] = [draw()]
            let length = 5 + Int(rng.next() % 8)
            while s.count < length {
                let follows = nextWords.next(after: s.last!).filter { $0.utf8.allSatisfy { $0 >= 97 && $0 <= 122 } && lexicon.contains($0) }
                if !follows.isEmpty, rng.unit() < 0.6 { s.append(follows[Int(rng.next() % UInt64(min(follows.count, 5)))]) } else { s.append(draw()) }
            }
            out.append(s)
        }
        return out
    }
}
