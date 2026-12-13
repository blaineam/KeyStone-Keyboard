// SPDX-License-Identifier: AGPL-3.0-or-later
import Testing
import Foundation
@testable import KeyStoneCore

private func path(for word: String, jitter: Double = 0.0) -> [SwipePoint] {
    var pts: [SwipePoint] = []
    let cs = word.compactMap { KeyGeometry.centers[$0] }
    for (i, c) in cs.enumerated() {
        pts.append(SwipePoint(x: c.x + jitter * (i % 2 == 0 ? 1 : -1), y: c.y + jitter))
        if i < cs.count - 1 {   // intermediate samples along the segment, like a real finger trace
            let n = cs[i + 1]
            for t in stride(from: 0.25, to: 1.0, by: 0.25) {
                pts.append(SwipePoint(x: c.x + (n.x - c.x) * t, y: c.y + (n.y - c.y) * t))
            }
        }
    }
    return pts
}

private func smallLexicon() -> Lexicon {
    let words: [(String, Double)] = [("hello", 0.9), ("help", 0.7), ("hell", 0.5), ("jello", 0.05), ("the", 1.0),
                                     ("tie", 0.3), ("this", 0.8), ("that", 0.9), ("what", 0.8), ("world", 0.7),
                                     ("word", 0.6), ("would", 0.8), ("good", 0.7), ("food", 0.5), ("keyboard", 0.3)]
    return Lexicon(entries: words.map { LexiconEntry(word: $0.0, frequency: $0.1) })
}

@Suite struct SwipeTests {
    @Test func decodesExactTraces() {
        let d = SwipeDecoder(lexicon: smallLexicon())
        for w in ["hello", "world", "keyboard", "would"] {
            #expect(d.decode(path(for: w)).first?.word == w, "expected \(w)")
        }
    }
    @Test func toleratesSloppyTraces() {
        let d = SwipeDecoder(lexicon: smallLexicon())
        #expect(d.decode(path(for: "world", jitter: 0.25)).first?.word == "world")
    }
    @Test func benchmarkRealLexicon() throws {
        let lex = try realLexicon()
        let d = SwipeDecoder(lexicon: lex)
        let clock = ContinuousClock()
        var results: [String] = []
        let t = clock.measure { for w in ["keyboard", "hello", "world", "thanks"] { results.append(d.decode(path(for: w, jitter: 0.12)).first?.word ?? "-") } }
        print("SPIKE 4 swipe decodes over \(lex.count) words: \(t) -> \(results)")
        print("SPIKE hello top:", d.decode(path(for: "hello", jitter: 0.12), limit: 5).map { "\($0.word)=\(String(format: "%.2f", $0.score))" })
        #expect(results == ["keyboard", "hello", "world", "thanks"])
        #expect(t < .milliseconds(2000))
    }
}

@Suite struct PairTests {
    @Test func pairsAndStepsOver() {
        #expect(PairedInsertion.edit(typing: "(", before: "foo", after: "") == .insert("()", cursorBack: 1))
        #expect(PairedInsertion.edit(typing: ")", before: "foo(", after: ")") == .stepOver)
        #expect(PairedInsertion.edit(typing: "'", before: "don", after: "") == .plain("'"))
        #expect(PairedInsertion.backspace(before: "x(", after: ")") == .deletePair)
        #expect(PairedInsertion.backspace(before: "x(", after: "y") == nil)
    }
}

@Suite struct CredentialTests {
    @Test func obscureRoundTrips() {
        let k = "abcDEF0123456789abcDEF0123456789abcDEF0123456789abcDEF0123456789"
        let o = Obscure.obscure(k)
        #expect(o != k && !o.contains(k.prefix(8)))
        #expect(Obscure.reveal(o) == k)
    }
    @Test func userKeyOverridesBuiltIn() {
        let built = Obscure.obscure("builtin")
        #expect(KlipyCredentials.resolve(userKey: "mine", builtInObscured: built) == "mine")
        #expect(KlipyCredentials.resolve(userKey: "  ", builtInObscured: built) == "builtin")
        #expect(KlipyCredentials.resolve(userKey: nil, builtInObscured: nil) == nil)
    }
}


private func realLexicon() throws -> Lexicon {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Keyboard/Resources/en.lex.txt")
    return Lexicon(tsv: try String(contentsOf: url, encoding: .utf8))
}
private func realEmoji() throws -> EmojiIndex {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Keyboard/Resources/emoji.en.tsv")
    return EmojiIndex(tsv: try String(contentsOf: url, encoding: .utf8))
}

@Suite struct SuggestionTests {
    @Test func correctsCommonTypos() throws {
        let e = SuggestionEngine(lexicon: try realLexicon())
        let cases = ["teh": "the", "adn": "and", "recieve": "receive", "helo": "hello", "becuase": "because",
                     "wierd": "weird", "definately": "definitely", "dont": "don't", "thier": "their", "wating": "waiting", "thnaks": "thanks", "freind": "friend", "beleive": "believe", "tommorow": "tomorrow"]
        var wrong: [String] = []
        for (typo, want) in cases where e.correction(for: typo) != want { wrong.append("\(typo)→\(e.correction(for: typo) ?? "nil") (want \(want))") }
        #expect(wrong.isEmpty, "\(wrong)")
    }
    /// Key presses that never arrive leave a letter missing; the correction should put it back.
    @Test func restoresDroppedLetters() throws {
        let e = SuggestionEngine(lexicon: try realLexicon())
        let cases = ["azy": "lazy", "jumed": "jumped", "scret": "secret", "univrse": "universe", "bown": "brown", "ovr": "over", "mon": "moon"]
        var wrong: [String] = []
        for (typo, want) in cases where e.correction(for: typo) != want { wrong.append("\(typo)→\(e.correction(for: typo) ?? "nil") (want \(want))") }
        #expect(wrong.isEmpty, "\(wrong)")
    }
    /// A tap near the edge between two keys goes to the letter that continues a real word.
    @Test func ambiguousTapsFollowContext() throws {
        let e = SuggestionEngine(lexicon: try realLexicon())
        #expect(e.prefersNeighbour(prefix: "thab", touched: "b", neighbour: "n", nearness: 0.5) == false)   // prefix itself is not a word start
        #expect(e.prefersNeighbour(prefix: "tha", touched: "b", neighbour: "n", nearness: 0.5))              // than/thank, not "thab"
        #expect(e.prefersNeighbour(prefix: "jumpe", touched: "s", neighbour: "d", nearness: 0.5))            // jumped
        #expect(e.prefersNeighbour(prefix: "th", touched: "e", neighbour: "r", nearness: 0.9) == false)      // "the" stays "the"
        #expect(e.prefersNeighbour(prefix: "", touched: "t", neighbour: "r", nearness: 1) == false)          // no context, no change
        #expect(e.prefersNeighbour(prefix: "do", touched: "g", neighbour: "f", nearness: 1) == false)        // dog stays dog
    }
    @Test func knownWordsAreNotCorrected() throws {
        let e = SuggestionEngine(lexicon: try realLexicon())
        for w in ["hello", "keyboard", "running", "swift"] { #expect(e.suggest(for: w).autocorrect == nil, "\(w)") }
    }
    @Test func completesAndKeepsCase() throws {
        let e = SuggestionEngine(lexicon: try realLexicon())
        let r = e.suggest(for: "Keyb")
        #expect(r.slots.contains { $0.text.hasPrefix("Keyb") && $0.kind == .word })
    }
    @Test func rejectedCorrectionIsRemembered() throws {
        var u = UserLexicon(); u.reject(typed: "teh", replacement: "the")
        let e = SuggestionEngine(lexicon: try realLexicon(), user: u)
        #expect(e.suggest(for: "teh").autocorrect == nil)
    }
    @Test func emojiSwapAndShortcode() throws {
        let e = SuggestionEngine(lexicon: try realLexicon(), emoji: try realEmoji())
        #expect(e.suggest(for: "pizza").slots.contains { $0.kind == .emoji && $0.text == "🍕" })
        #expect(e.suggest(for: ":smil").slots.allSatisfy { $0.kind == .shortcode } && !e.suggest(for: ":smil").slots.isEmpty)
        #expect(EmojiIndex.toneVariants(of: "👍").count == 5)
    }
    @Test func benchmarkSuggestions() throws {
        let e = SuggestionEngine(lexicon: try realLexicon(), emoji: try realEmoji())
        let clock = ContinuousClock()
        let t = clock.measure { for w in ["recieve", "helo", "keyb", "wierd", "definately"] { _ = e.suggest(for: w) } }
        print("SPIKE 5 suggestion lookups: \(t)")
        #expect(t < .milliseconds(2000))
    }
}

@Suite struct HistoryTests {
    @Test func undoRedoAndCoalescing() {
        var h = EditHistory()
        h.record(EditOp(inserted: "h"), coalesce: true); h.record(EditOp(inserted: "i"), coalesce: true)
        #expect(h.undoStack.count == 1 && h.undoStack[0].inserted == "hi")
        #expect(h.undo() == EditOp(removed: "hi", inserted: ""))
        #expect(h.redo() == EditOp(removed: "", inserted: "hi"))
    }
}


@Suite struct TypingScoreTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func streakGrowsAndBreaksOnBackspace() {
        var s = TypingScore()
        for _ in 0..<10 { s.typed(now: t0) }
        #expect(s.streak == 10)
        s.deleted(now: t0)
        #expect(s.streak == 0 && s.errorsToday == 1 && s.bestStreak == 10)
    }
    @Test func deletingOldTextIsNotAMistake() {
        var s = TypingScore()
        s.deleted(now: t0)
        #expect(s.errorsToday == 0)
    }
    @Test func milestonesFireOnce() {
        var s = TypingScore(); var hits: [Int] = []
        for _ in 0..<110 { if let m = s.typed(now: t0) { hits.append(m) } }
        #expect(hits == [25, 50, 100])
    }
    @Test func milestoneDoesNotRepeatAfterABreak() {
        var s = TypingScore(); var hits: [Int] = []
        for _ in 0..<25 { if let m = s.typed(now: t0) { hits.append(m) } }
        s.deleted(now: t0)
        for _ in 0..<25 { if let m = s.typed(now: t0) { hits.append(m) } }
        #expect(hits == [25])
    }
    @Test func dayStreakNeedsVolumeAndAccuracyAndConsecutiveDays() {
        var s = TypingScore()
        for _ in 0..<49 { s.typed(now: t0) }
        #expect(s.currentDayStreak(now: t0) == 0)
        s.typed(now: t0)
        #expect(s.currentDayStreak(now: t0) == 1)
        let d2 = t0.addingTimeInterval(86400)
        for _ in 0..<50 { s.typed(now: d2) }
        #expect(s.currentDayStreak(now: d2) == 2)
        let d4 = t0.addingTimeInterval(86400 * 4)
        #expect(s.currentDayStreak(now: d4) == 0)
    }
    @Test func accuracyIsShareOfKeysNotCorrected() {
        var s = TypingScore()
        for _ in 0..<20 { s.typed(now: t0) }
        s.deleted(now: t0); s.deleted(now: t0)
        #expect(abs(s.accuracyToday - 0.9) < 0.0001)
    }
}

/// Runs against the word list and proper-form table the keyboard ships.
@Suite struct ShippedAutocorrectTests {
    static let engine: SuggestionEngine = {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Keyboard/Resources")
        let proper = ProperForms(text: try! String(contentsOf: dir.appendingPathComponent("casing.en.txt"), encoding: .utf8))
        let lex = Lexicon(tsv: try! String(contentsOf: dir.appendingPathComponent("en.lex.txt"), encoding: .utf8), extraWords: proper.words)
        return SuggestionEngine(lexicon: lex, proper: proper)
    }()
    func fix(_ typed: String) -> String { Self.engine.suggest(for: typed, emojiSwaps: false).autocorrect ?? typed }

    @Test func capitalisesBrandsAndProperNouns() {
        for (typed, want) in [("iphone", "iPhone"), ("Iphone", "iPhone"), ("ipad", "iPad"), ("macbook", "MacBook"), ("youtube", "YouTube"),
                              ("facebook", "Facebook"), ("wifi", "Wi-Fi"), ("github", "GitHub"), ("monday", "Monday"), ("january", "January"),
                              ("california", "California"), ("christmas", "Christmas"), ("usa", "USA"), ("i", "I"), ("mcdonalds", "McDonald's")] {
            #expect(fix(typed) == want, "\(typed)")
        }
    }
    @Test func leavesOrdinaryWordsAlone() {
        for w in ["apple", "amazon", "target", "may", "march", "will", "rose", "mark", "windows", "it", "us", "hello", "the", "pin", "led"] { #expect(fix(w) == w, "\(w)") }
        #expect(fix("iPhone") == "iPhone"); #expect(fix("Monday") == "Monday"); #expect(fix("IPHONE") == "IPHONE"); #expect(fix("I") == "I")
    }
    @Test func fixesContractions() {
        for (typed, want) in [("dont", "don't"), ("Dont", "Don't"), ("cant", "can't"), ("im", "I'm"), ("i'm", "I'm"), ("ive", "I've"), ("thats", "that's"), ("alot", "a lot")] {
            #expect(fix(typed) == want, "\(typed)")
        }
    }
    @Test func correctsMisspellingsToProperForms() {
        #expect(fix("iphne") == "iPhone"); #expect(fix("youtub") == "YouTube"); #expect(fix("facebok") == "Facebook");
        let s = Self.engine.suggest(for: "iph", emojiSwaps: false).slots.map(\.text)
        #expect(s.contains("iPhone"))
    }
    @Test func correctsCommonTypos() {
        let pairs = [("teh","the"),("hte","the"),("adn","and"),("recieve","receive"),("definately","definitely"),("seperate","separate"),("tommorow","tomorrow"),
                     ("becuase","because"),("wich","which"),("thier","their"),("freind","friend"),("occured","occurred"),("untill","until"),("wierd","weird"),
                     ("acheive","achieve"),("beleive","believe"),("goverment","government"),("happend","happened"),("realy","really"),("somthing","something"),
                     ("probaly","probably"),("tonigt","tonight"),("thnks","thanks"),("plese","please"),("abput","about"),("yiu","you"),("anf","and"),("tge","the"),
                     ("ypu","you"),("waht","what"),("jsut","just"),("taht","that"),("didnt","didn't"),("helo","hello"),("wrok","work"),("wokr","work"),
                     ("meetign","meeting"),("tomorow","tomorrow"),("litle","little"),("peopel","people"),("goign","going"),("mornign","morning"),
                     ("thsi","this"),("whta","what"),("konw","know"),("liek","like"),("tiem","time"),("soem","some")]
        let missed = pairs.filter { fix($0.0) != $0.1 }.map { "\($0.0)->\(fix($0.0))" }
        #expect(missed.isEmpty, "\(missed)")
        for w in ["form", "gonna", "wanna", "from", "there", "their"] { #expect(fix(w) == w) }
    }
    @Test func undoneReplacementsStayUndone() {
        let e = SuggestionEngine(lexicon: Self.engine.lexicon, proper: Self.engine.proper)
        e.user.reject(typed: "iphone", replacement: "iPhone")
        #expect(e.suggest(for: "iphone", emojiSwaps: false).autocorrect == nil)
    }
}
