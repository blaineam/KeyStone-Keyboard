// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import KeyStoneCore

// Usage: keystone-tool simulate <en.lex.txt> <next.en.txt>     measures typing accuracy with simulated taps
if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "simulate" {
    let lexText = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
    let next = NextWords(data: try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])))
    let full = Lexicon(tsv: lexText)
    // Every 25th less-common word is hidden from the keyboard's dictionary but still typed: names and words it does not know.
    var kept: [LexiconEntry] = []
    for (i, e) in full.entries.sorted(by: { $0.frequency > $1.frequency }).enumerated() where !(i > 3000 && i % 25 == 0) { kept.append(e) }
    let sentences = TypingSimulator.sentences(lexicon: full, nextWords: next, count: Int(ProcessInfo.processInfo.environment["N"] ?? "") ?? 3000)
    func run(_ name: String, sigma: Double = 0.26, _ tune: (inout SuggestionEngine.Tuning, inout TypingSimulator.Config) -> Void) {
        let engine = SuggestionEngine(lexicon: Lexicon(entries: kept), nextWords: next)
        var config = TypingSimulator.Config(); config.sigmaX = sigma
        tune(&engine.tuning, &config)
        let r = TypingSimulator(engine: engine).run(sentences: sentences, config: config, keepSamples: Int(ProcessInfo.processInfo.environment["SAMPLES"] ?? "") ?? 0)
        print(name.padding(toLength: 44, withPad: " ", startingAt: 0), r)
        for s in r.samples { print(s) }
    }
    for sigma in [0.22, 0.30] {
        print("--- finger spread \(sigma) of a key")
        run("no help", sigma: sigma) { t, c in c.autocorrect = false; c.neighbourPick = false }
        run("before: adjacency-only autocorrect", sigma: sigma) { t, c in t.spatial = false; t.split = false; t.rareWordRatio = 0; t.twoLetter = false }
        run("now: touch-aware, split, rare-word fix", sigma: sigma) { _, _ in }
        run("now without the edge rule", sigma: sigma) { _, c in c.neighbourPick = false }
        run("slips 2%: as shipped in 1.0.1", sigma: sigma) { t, c in c.slip = 0.02; t.rareCostPerDecade = 0.08; t.rareCostCeiling = 1.0; t.contextLift = 8; t.fragmentPenalty = 1; t.squareSlipCost = 1.0; t.frequencyWeight = 0.15; t.droppedLetterBonus = 0.8; t.strayLetterCost = 0.85; t.firstLetterPenalty = 0.5; t.personalLift = 1; t.squareTapRatio = 0 }
        run("slips 2%: now", sigma: sigma) { _, c in c.slip = 0.02 }
        if let sweep = ProcessInfo.processInfo.environment["SWEEP"] {
            for combo in sweep.split(separator: ";") {
                let v = combo.split(separator: ",").compactMap { Double($0) }
                for slip in [0.0, 0.02] { run("  slip \(slip) sq \(v[0]) fw \(v[1]) drop \(v[2])", sigma: sigma) { t, c in c.slip = slip; t.squareSlipCost = v[0]; t.frequencyWeight = v[1]; t.droppedLetterBonus = v[2] } }
            }
        }
    }
    print("--- number row showing: fingers that go too high land on a digit (negative bias = higher on the key)")
    for (spread, bias) in [(0.20, 0.0), (0.26, 0.0), (0.26, -0.10), (0.30, -0.15)] {
        run("spread \(spread) bias \(bias): build 72 (fix at the space)", sigma: 0.26) { _, c in c.numberRow = true; c.verticalPick = false; c.sigmaY = spread; c.biasY = bias }
        run("spread \(spread) bias \(bias): with the touch zone", sigma: 0.26) { _, c in c.numberRow = true; c.sigmaY = spread; c.biasY = bias }
    }
    if ProcessInfo.processInfo.environment["ZONES"] != nil {
        for z in [0.3, 0.42, 0.55, 0.7] { for st in [0.4, 0.6, 0.8] {
            run("zone \(z) start \(st) (spread .26 bias -.1)", sigma: 0.26) { t, c in c.numberRow = true; c.sigmaY = 0.26; c.biasY = -0.10; t.digitZone = z; t.digitStartNearness = st }
        } }
    }
    print("--- a typist who never misses (anything wrong here is the keyboard's doing)")
    run("as shipped in 1.0.1", sigma: 0.03) { t, c in c.sigmaY = 0.03; t.rareCostPerDecade = 0.08; t.rareCostCeiling = 1.0; t.contextLift = 8; t.fragmentPenalty = 1; t.squareSlipCost = 1.0; t.frequencyWeight = 0.15; t.droppedLetterBonus = 0.8; t.strayLetterCost = 0.85; t.firstLetterPenalty = 0.5; t.personalLift = 1; t.squareTapRatio = 0 }
    run("now", sigma: 0.03) { _, c in c.sigmaY = 0.03 }
    if let sweep = ProcessInfo.processInfo.environment["SWEEP"] {
        for combo in sweep.split(separator: ";") {
            let v = combo.split(separator: ",").compactMap { Double($0) }
            run("  sq \(v[0]) fw \(v[1]) drop \(v[2])", sigma: 0.03) { t, c in c.sigmaY = 0.03; t.squareSlipCost = v[0]; t.frequencyWeight = v[1]; t.droppedLetterBonus = v[2] }
        }
    }
    exit(0)
}
// Usage: KLIPY_APP_KEY=... keystone-tool <output.swift>
// Writes the obscured built-in key (or nil when unset) so no plain key is ever committed.
guard CommandLine.arguments.count == 2 else { FileHandle.standardError.write(Data("usage: keystone-tool <out.swift>\n".utf8)); exit(2) }
let key = ProcessInfo.processInfo.environment["KLIPY_APP_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
let literal = key.isEmpty ? "nil" : "\"\(Obscure.obscure(key))\""
let source = """
// GENERATED by keystone-tool. Do not edit or commit.
enum KlipyBuiltIn { static let obscured: String? = \(literal) }

"""
try source.write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
print(key.isEmpty ? "wrote nil built-in key" : "wrote obscured built-in key (\(key.count) chars)")
