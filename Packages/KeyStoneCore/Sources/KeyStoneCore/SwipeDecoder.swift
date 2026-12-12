// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

public struct SwipePoint: Sendable { public var x: Double; public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y } }

public struct SwipeCandidate: Sendable { public let word: String; public let score: Double }

/// Geometric swipe decoder (SHARK2-style): resample the user path and each candidate word's ideal
/// path to N points, compare mean point distance, combine with word frequency. Coordinates are in
/// KeyGeometry unit space.
public struct SwipeDecoder: Sendable {
    public let lexicon: Lexicon
    public var samples = 32
    public var endRadius = 1.4          // key widths: how far from a key centre a path end may be
    public var shapeWeight = 1.0
    public var frequencyWeight = 0.12
    public var endpointWeight = 1.2

    public init(lexicon: Lexicon) { self.lexicon = lexicon }

    public func decode(_ path: [SwipePoint], limit: Int = 5) -> [SwipeCandidate] {
        guard path.count >= 2, let first = path.first, let last = path.last else { return [] }
        let firsts = Self.keysNear(first, radius: endRadius)
        let lasts = Self.keysNear(last, radius: endRadius)
        guard !firsts.isEmpty, !lasts.isEmpty else { return [] }
        let user = Self.resample(path.map { ($0.x, $0.y) }, count: samples)
        let userLen = Self.length(path.map { ($0.x, $0.y) })
        var scored: [SwipeCandidate] = []
        var cutoff = Double.infinity            // score of the current limit-th best
        for idx in lexicon.entryIndices(firstNear: firsts, lastNear: lasts) {
            let e = lexicon.entries[Int(idx)]
            guard let ideal = Self.idealPath(for: e.word) else { continue }
            // Cheap reject: a word whose ideal path is far longer/shorter than the trace cannot match.
            let idealLen = Self.length(ideal)
            if idealLen > userLen * 1.8 + 1.5 || idealLen * 1.8 + 1.5 < userLen { continue }
            let freqTerm = -frequencyWeight * log(max(e.frequency, 1e-9))
            // Early abandon: shape distance is added to freqTerm, so stop once it cannot beat the cutoff.
            let idealR = Self.resample(ideal, count: samples)
            // First and last key matter most: weight how far the trace ends are from those key centres.
            let ends = hypot(user[0].0 - idealR[0].0, user[0].1 - idealR[0].1)
                + hypot(user[samples - 1].0 - idealR[samples - 1].0, user[samples - 1].1 - idealR[samples - 1].1)
            let endTerm = endpointWeight * ends
            guard let shape = Self.meanDistance(user, idealR, abandonAbove: (cutoff - freqTerm - endTerm) / shapeWeight) else { continue }
            scored.append(SwipeCandidate(word: e.word, score: shapeWeight * shape + endTerm + freqTerm))
            if scored.count >= limit * 4 {
                scored.sort { $0.score < $1.score }
                scored.removeLast(scored.count - limit)
                cutoff = scored[limit - 1].score
            }
        }
        scored.sort { $0.score < $1.score }
        return Array(scored.prefix(limit))
    }

    static func keysNear(_ p: SwipePoint, radius: Double) -> [Character] {
        KeyGeometry.centers.filter { KeyGeometry.distance($0.value, (p.x, p.y)) <= radius }
            .sorted { KeyGeometry.distance($0.value, (p.x, p.y)) < KeyGeometry.distance($1.value, (p.x, p.y)) }
            .map(\.key)
    }

    static func idealPath(for word: String) -> [(Double, Double)]? {
        var pts: [(Double, Double)] = []
        for ch in word where ch != "'" { guard let c = KeyGeometry.centers[ch] else { return nil }; pts.append((c.x, c.y)) }
        return pts.count >= 2 ? pts : nil
    }

    static func resample(_ pts: [(Double, Double)], count n: Int) -> [(Double, Double)] {
        var lengths = [0.0]
        for i in 1..<pts.count { lengths.append(lengths[i - 1] + hypot(pts[i].0 - pts[i - 1].0, pts[i].1 - pts[i - 1].1)) }
        let total = lengths.last!
        guard total > 0 else { return Array(repeating: pts[0], count: n) }
        var out: [(Double, Double)] = []
        var seg = 1
        for k in 0..<n {
            let target = total * Double(k) / Double(n - 1)
            while seg < lengths.count - 1 && lengths[seg] < target { seg += 1 }
            let span = lengths[seg] - lengths[seg - 1]
            let t = span > 0 ? (target - lengths[seg - 1]) / span : 0
            out.append((pts[seg - 1].0 + (pts[seg].0 - pts[seg - 1].0) * t,
                        pts[seg - 1].1 + (pts[seg].1 - pts[seg - 1].1) * t))
        }
        return out
    }

    static func length(_ pts: [(Double, Double)]) -> Double {
        var l = 0.0
        for i in 1..<pts.count { l += hypot(pts[i].0 - pts[i - 1].0, pts[i].1 - pts[i - 1].1) }
        return l
    }

    /// Mean point distance, or nil once the running total proves it will exceed `abandonAbove`.
    static func meanDistance(_ a: [(Double, Double)], _ b: [(Double, Double)], abandonAbove: Double = .infinity) -> Double? {
        let limit = abandonAbove * Double(a.count)
        var s = 0.0
        for i in 0..<a.count {
            s += hypot(a[i].0 - b[i].0, a[i].1 - b[i].1)
            if s > limit { return nil }
        }
        return s / Double(a.count)
    }
}
