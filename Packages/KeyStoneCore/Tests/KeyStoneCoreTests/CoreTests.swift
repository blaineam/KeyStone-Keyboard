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

/// Emoji of people are suggested in the gender the user picks for them, one emoji at a time.
@Suite struct EmojiGenderTests {
    private func engine(_ user: UserLexicon = UserLexicon()) throws -> SuggestionEngine {
        SuggestionEngine(lexicon: try realLexicon(), user: user, emoji: try realEmoji())
    }
    private func emoji(_ e: SuggestionEngine, _ word: String) -> String? { e.suggest(for: word).slots.first { $0.kind == .emoji }?.text }

    @Test func familiesHoldTheSamePersonInEveryGender() throws {
        let i = try realEmoji()
        for (e, family, gender) in [("🤷", "🤷", EmojiGender.neutral), ("🤷‍♀️", "🤷", .woman), ("🤷🏽‍♂️", "🤷", .man), ("👩‍🏫", "🧑‍🏫", .woman), ("👨🏿‍💻", "🧑‍💻", .man),
                                    ("🕵️‍♂️", "🕵", .man), ("🤴", "🫅", .man), ("🎅", "🧑‍🎄", .man), ("💃", "🕺", .woman)] {
            let g = i.gender(of: e)
            #expect(g?.family == family && g?.gender == gender, "\(e): \(String(describing: g))")
        }
        for e in ["😀", "🍕", "👨‍👩‍👧", "👩‍👦", "👫", "👭", "♂️", "🧕", "👩‍❤️‍👨"] { #expect(i.gender(of: e) == nil, "\(e)") }
    }
    @Test func nothingChangesUntilTheUserPicks() throws {
        let e = try engine()
        #expect(emoji(e, "shrug") == "🤷")
        #expect(emoji(e, "teacher") == "🧑‍🏫")
    }
    @Test func onePickIsLearnedForThatEmojiAlone() throws {
        let e = try engine()
        e.observe(pickedEmoji: "🤷‍♂️"); e.observe(pickedEmoji: "🤦‍♀️")
        #expect(emoji(e, "shrug") == "🤷‍♂️")
        #expect(emoji(e, "facepalm") == "🤦‍♀️")
        #expect(emoji(e, "teacher") == "🧑‍🏫")
        #expect(emoji(e, "pizza") == "🍕")
    }
    @Test func aSettledHabitOutlastsAStrayPickAndStillChanges() throws {
        let e = try engine()
        for _ in 0..<5 { e.observe(pickedEmoji: "🤷‍♂️") }
        e.observe(pickedEmoji: "🤷‍♀️")
        #expect(emoji(e, "shrug") == "🤷‍♂️")
        for _ in 0..<2 { e.observe(pickedEmoji: "🤷‍♀️") }
        #expect(emoji(e, "shrug") == "🤷‍♀️")
        for _ in 0..<3 { e.observe(pickedEmoji: "🤷") }
        #expect(emoji(e, "shrug") == "🤷")
    }
    @Test func theSettingCoversEmojiNotPickedYet() throws {
        let e = try engine()
        e.emojiGender = .woman
        e.observe(pickedEmoji: "🤷‍♂️")
        #expect(emoji(e, "shrug") == "🤷‍♂️")
        #expect(emoji(e, "facepalm") == "🤦‍♀️")
        #expect(emoji(e, "teacher") == "👩‍🏫")
        e.observe(pickedEmoji: "🧑‍🏫")
        #expect(emoji(e, "teacher") == "🧑‍🏫")
        e.emojiGender = .man
        #expect(emoji(e, "dance") == "🕺")
    }
    /// A word that names a gender keeps it, whatever the user usually picks.
    @Test func aGenderedWordKeepsItsGender() throws {
        let e = try engine()
        e.emojiGender = .man
        for (w, want) in [("queen", "👸"), ("princess", "👸"), ("grandma", "👵"), ("mermaid", "🧜‍♀️"), ("woman", "👩"), ("girl", "👧"), ("person", "🧑")] { #expect(emoji(e, w) == want, "\(w)") }
        e.emojiGender = .woman
        for (w, want) in [("prince", "🤴"), ("grandpa", "👴"), ("man", "👨"), ("boy", "👦")] { #expect(emoji(e, w) == want, "\(w)") }
    }
    @Test func shortcodesPutTheUsualGenderFirst() throws {
        let e = try engine()
        #expect(e.suggest(for: ":shrug").slots.map(\.text) == ["🤷", "🤷‍♂️", "🤷‍♀️"])
        e.observe(pickedEmoji: "🤷‍♀️")
        #expect(e.suggest(for: ":shrug").slots.map(\.text) == ["🤷‍♀️", "🤷", "🤷‍♂️"])
    }
    /// Emoji used before this version count, but a neutral one may only have been accepted because nothing else was offered.
    @Test func recentsAreLearnedNewestLast() throws {
        let e = try engine()
        e.learnGenders(fromRecents: ["🤷", "🤷‍♂️", "🍕", "🤷‍♀️", "🤦"])
        #expect(emoji(e, "shrug") == "🤷‍♂️")
        #expect(e.user.pickedGender(family: "🤦") == nil)
    }
    @Test func picksAreSavedAndOlderFilesStillLoad() throws {
        var u = UserLexicon(); u.notePick(family: "🤷", gender: .man)
        #expect(try JSONDecoder().decode(UserLexicon.self, from: JSONEncoder().encode(u)).pickedGender(family: "🤷") == .man)
        #expect(try JSONDecoder().decode(UserLexicon.self, from: Data(#"{"counts":{"hi":2}}"#.utf8)).emojiGenders.isEmpty)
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

@Suite struct LearningTests {
    static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Keyboard/Resources")
    static let next = NextWords(data: try! Data(contentsOf: dir.appendingPathComponent("next.en.txt")))
    func engine() -> SuggestionEngine {
        let base = ShippedAutocorrectTests.engine
        return SuggestionEngine(lexicon: base.lexicon, proper: base.proper, nextWords: Self.next)
    }
    func words(_ r: SuggestionResult) -> [String] { r.slots.map(\.text) }

    @Test func nextWordTableLookups() {
        #expect(Self.next.next(after: "thank").first == "you")
        #expect(Self.next.next(after: "want").first == "to")
        #expect(Self.next.next(after: "Don't").contains("know"))
        #expect(Self.next.next(after: "a").isEmpty == false)             // first line of the file
        #expect(Self.next.next(after: "zzzzqq").isEmpty)
        #expect(Self.next.next(after: "").isEmpty)
        #expect(Self.next.next(after: "tha").isEmpty)                    // a prefix of another line's word is not a match
        let small = NextWords(text: "a\tb c\nab\td\nb\te\n")
        #expect(small.next(after: "a") == ["b", "c"]); #expect(small.next(after: "ab") == ["d"]); #expect(small.next(after: "b") == ["e"])
        #expect(small.next(after: "aa").isEmpty); #expect(small.next(after: "c").isEmpty); #expect(NextWords().next(after: "a").isEmpty)
    }
    @Test func everyTableLineIsReachable() throws {
        let text = try String(contentsOf: Self.dir.appendingPathComponent("next.en.txt"), encoding: .utf8)
        var n = 0
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            #expect(Self.next.next(after: String(parts[0])) == parts[1].split(separator: " ").map(String.init), "\(parts[0])")
            n += 1
        }
        #expect(n > 10_000)
    }
    @Test func readsTheSentenceContext() {
        #expect(SuggestionEngine.context(before: "see you ").previous == "you")
        #expect(SuggestionEngine.context(before: "I don’t ").previous == "don't")
        #expect(SuggestionEngine.context(before: "").sentenceStart)
        #expect(SuggestionEngine.context(before: "Done. ").sentenceStart)
        #expect(SuggestionEngine.context(before: "Done. ").previous == nil)
        #expect(SuggestionEngine.context(before: "one, ").previous == nil)
        #expect(SuggestionEngine.context(before: "one, ").sentenceStart == false)
    }
    @Test func predictsTheNextWord() {
        let e = engine()
        #expect(e.predictions(before: "thank ").first == "you")
        #expect(e.predictions(before: "I want ").first == "to")
        e.observe(word: "i", before: "zebra ", byHand: false); e.observe(word: "i", before: "zebra ", byHand: false)
        #expect(e.predictions(before: "zebra ").first == "I")              // proper forms apply
        #expect(e.predictions(before: "").isEmpty)
        #expect(e.predictions(before: "Done. ").isEmpty)
        #expect(e.predictions(before: "thank ").count == 3)
    }
    @Test func learnsTheUsersNextWords() {
        let e = engine()
        e.observe(word: "Soren", before: "ask ", byHand: true)
        #expect(e.predictions(before: "ask ").contains("Soren") == false)      // once is not a habit
        e.observe(word: "Soren", before: "please ask ", byHand: true)
        #expect(e.predictions(before: "ask ").first == "Soren")
    }
    @Test func learnsCapitalisation() {
        let e = engine()
        #expect(e.suggest(for: "soren", emojiSwaps: false).autocorrect != "Soren")
        e.observe(word: "Soren", before: "", byHand: true)                    // start of a sentence: no evidence
        e.observe(word: "Soren", before: "Hi. ", byHand: true)
        #expect(e.user.preferredForm(for: "soren", strict: false) == nil)
        e.observe(word: "Soren", before: "ask ", byHand: true)
        e.observe(word: "Soren", before: "with ", byHand: true)
        #expect(e.suggest(for: "soren", emojiSwaps: false).autocorrect == "Soren")
        #expect(words(e.suggest(for: "sor", emojiSwaps: false)).contains("Soren"))
        #expect(e.suggest(for: "Soren", emojiSwaps: false).autocorrect == nil)
        // An internal capital counts wherever it is typed.
        e.observe(word: "ZorbLax", before: "", byHand: true); e.observe(word: "ZorbLax", before: "", byHand: true)
        #expect(e.suggest(for: "zorblax", emojiSwaps: false).autocorrect == "ZorbLax")
        // Undoing the capital stops it.
        e.user.reject(typed: "soren", replacement: "Soren")
        #expect(e.suggest(for: "soren", emojiSwaps: false).autocorrect == nil)
    }
    @Test func ordinaryWordsNeedMoreEvidenceAndSentenceStartsDoNotCount() {
        let e = engine()
        for _ in 0..<10 { e.observe(word: "Hello", before: "Done. ", byHand: true) }
        #expect(e.suggest(for: "hello", emojiSwaps: false).autocorrect == nil)
        e.observe(word: "Hello", before: "say ", byHand: true); e.observe(word: "Hello", before: "say ", byHand: true)
        #expect(e.suggest(for: "hello", emojiSwaps: false).autocorrect == nil)           // two is enough only for new words
        e.observe(word: "hello", before: "say ", byHand: true)
        e.observe(word: "Hello", before: "say ", byHand: true)
        #expect(e.suggest(for: "hello", emojiSwaps: false).autocorrect == nil)           // typed lowercase too: not consistent
        // Words the keyboard wrote itself are not evidence.
        for _ in 0..<5 { e.observe(word: "World", before: "the ", byHand: false) }
        #expect(e.suggest(for: "world", emojiSwaps: false).autocorrect == nil)
    }
    @Test func favouriteWordsRankHigher() {
        let e = engine()
        let before = words(e.suggest(for: "cons", emojiSwaps: false))
        #expect(before.contains("constellation") == false)
        for _ in 0..<3 { e.observe(word: "constellation", before: "the ", byHand: true) }
        #expect(words(e.suggest(for: "cons", emojiSwaps: false))[1] == "constellation")
        // And corrections lean towards them.
        let c = engine()
        let plain = c.correction(for: "cosntellation")
        #expect(plain == "constellation")
        let d = engine()
        let was = d.correction(for: "frmo")
        for _ in 0..<40 { d.observe(word: "frog", before: "the ", byHand: true) }
        #expect(was == "from"); #expect(d.correction(for: "frmo") == "from")              // habit never beats a clear transposition
    }
    @Test func learnedWordsBecomeCorrectionTargets() {
        let e = engine()
        #expect(e.correction(for: "zorblaxx") == nil)
        e.observe(word: "zorblax", before: "the ", byHand: true); e.observe(word: "zorblax", before: "the ", byHand: true)
        #expect(e.correction(for: "zorblaxx") == "zorblax")
        #expect(e.correction(for: "zroblax") == "zorblax")
    }
    @Test func rememberedCorrections() {
        let e = engine()
        #expect(e.suggest(for: "wrk", emojiSwaps: false).autocorrect != "wreck")
        e.user.accept(typed: "wrk", replacement: "wreck")
        #expect(e.suggest(for: "wrk", emojiSwaps: false).autocorrect != "wreck")          // once is not a habit
        e.user.accept(typed: "wrk", replacement: "wreck")
        #expect(e.suggest(for: "wrk", emojiSwaps: false).autocorrect == "wreck")
        #expect(e.suggest(for: "Wrk", emojiSwaps: false).autocorrect == "Wreck")
        e.user.reject(typed: "wrk", replacement: "wreck")
        #expect(e.suggest(for: "wrk", emojiSwaps: false).autocorrect == nil)              // undone: the typed word is now the user's
    }
    @Test func contextSteersCompletions() {
        let e = engine()
        let alone = words(e.suggest(for: "y", emojiSwaps: false))
        let after = words(e.suggest(for: "y", emojiSwaps: false, after: "thank"))
        #expect(after[1] == "you"); #expect(alone.count == 3)
    }
    @Test func olderLearningFilesStillLoad() throws {
        let old = #"{"counts":{"soren":3},"rejected":["teh->the"]}"#
        let u = try JSONDecoder().decode(UserLexicon.self, from: Data(old.utf8))
        #expect(u.knows("soren")); #expect(u.isRejected(typed: "teh", replacement: "the")); #expect(u.pairs.isEmpty)
        var v = u; v.notePair(previous: "ask", next: "soren"); v.accept(typed: "adn", replacement: "and"); v.noteCase(of: "Soren", sentenceStart: false)
        #expect(try JSONDecoder().decode(UserLexicon.self, from: JSONEncoder().encode(v)) == v)
    }
    @Test func learningStaysBounded() {
        var u = UserLexicon()
        for i in 0..<13_000 { u.learn("w" + String(i, radix: 26).map { String(UnicodeScalar(UInt8(97 + Int(String($0), radix: 26)!))) }.joined()) }
        #expect(u.counts.count <= 12_000)
        for i in 0..<60 { u.notePair(previous: "the", next: "n" + String(repeating: "a", count: i % 20 + 1) + String(UnicodeScalar(UInt8(97 + i % 26)))) }
        #expect((u.pairs["the"] ?? [:]).count <= 24)
    }
}

@Suite struct ProGrantsTests {
    @Test func nothingHeldIsFree() { #expect(!ProGrants().isPro) }
    @Test func ownPurchaseAlone() { #expect(ProGrants(own: true).isPro) }
    @Test func suiteAlone() { #expect(ProGrants(suite: true).isPro) }
    @Test func both() { #expect(ProGrants(own: true, suite: true).isPro) }
    @Test func suiteLapsesWhileOwnHolds() {
        let g = ProGrants(own: true, suite: true).settingSuite(false)
        #expect(g.isPro); #expect(g.own); #expect(!g.suite)
    }
    @Test func ownRefundedWhileSuiteHolds() {
        let g = ProGrants(own: true, suite: true).settingOwn(false)
        #expect(g.isPro); #expect(g.suite); #expect(!g.own)
    }
    @Test func lastGrantLapsingLocksPro() {
        #expect(!ProGrants(suite: true).settingSuite(false).isPro)
        #expect(!ProGrants(own: true).settingOwn(false).isPro)
    }
    @Test func suiteNeverRemovesOwn() {
        #expect(ProGrants(own: true).settingSuite(true).settingSuite(false).own)
    }
    @Test func unstoredFlagsFallBackToTheCache() {
        #expect(ProGrants.load(own: nil, suite: nil, fallbackOwn: false, fallbackSuite: true).isPro)
        #expect(!ProGrants.load(own: false, suite: nil, fallbackOwn: true, fallbackSuite: false).own)   // a stored answer beats the cache
    }
}

/// The typing model measured with simulated taps (see TypingSimulator), so a change that makes typing worse fails here.
@Suite struct TypingModelTests {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Keyboard/Resources")
    static let lexicon = Lexicon(tsv: try! String(contentsOf: resources.appendingPathComponent("en.lex.txt"), encoding: .utf8))
    static let next = NextWords(data: try! Data(contentsOf: resources.appendingPathComponent("next.en.txt")))
    func engine() -> SuggestionEngine { SuggestionEngine(lexicon: Self.lexicon, nextWords: Self.next) }
    func centre(_ word: String) -> [TouchPoint] { word.map { let c = KeyGeometry.centers[$0]!; return TouchPoint(x: c.x, y: c.y) } }

    @Test func aTapOnTheBorderCanBeEitherLetter() {
        let e = engine()
        // "fir" is a word. Typed with the middle tap on the border of i and o, "for" is what was meant.
        var taps = centre("fir"); taps[1].x = 8.48
        #expect(e.suggest(for: "fir", emojiSwaps: false, touches: taps).autocorrect == "for")
        // Without tap positions nothing changes for known words.
        #expect(e.suggest(for: "fir", emojiSwaps: false).autocorrect == nil)
    }
    @Test func aTapSquareOnTheNextKeyIsStillReadAsTheCommonWord() {
        let e = engine()
        // "for" is about 1,600 times more common than "fir": a finger that landed in the middle of i meant o.
        #expect(e.suggest(for: "fir", emojiSwaps: false, touches: centre("fir")).autocorrect == "for")
        // Pairs that are both everyday words are left alone when the taps are square on their keys.
        for w in ["then", "them", "of", "if", "on", "in", "out", "our", "this", "thus", "form", "from", "hi", "ok"] {
            #expect(e.suggest(for: w, emojiSwaps: false, touches: centre(w)).autocorrect == nil, "\(w)")
        }
        // Even when the other word is the one that usually follows.
        for (prev, w) in [("is", "on"), ("to", "ad"), ("the", "gas"), ("and", "thus"), ("the", "pill"), ("my", "id")] {
            #expect(e.suggest(for: w, emojiSwaps: false, after: prev, touches: centre(w)).autocorrect == nil, "\(prev) \(w)")
        }
    }
    @Test func thePreviousWordDecidesBetweenTwoRealWords() {
        let e = engine()
        // "ny" is in the word list (an abbreviation). After "in" or at the start of a sentence, "my" was meant.
        #expect(e.suggest(for: "ny", emojiSwaps: false, after: "in", touches: centre("ny")).autocorrect == "my")
        #expect(e.suggest(for: "Ny", emojiSwaps: false, touches: centre("ny")).autocorrect == "My")
        #expect(e.suggest(for: "fir", emojiSwaps: false, after: "waiting", touches: centre("fir")).autocorrect == "for")
    }
    @Test func aSquareSlipPicksTheWordWithTheNeighbouringLetter() {
        let e = engine()
        // One finger on the key beside the right one. The fix is the word with that neighbour, not a shorter or longer word.
        for (typed, meant) in [("hamd", "hand"), ("snd", "and"), ("dor", "for"), ("thid", "this"), ("bew", "new"), ("tge", "the"), ("wirh", "with")] {
            #expect(e.suggest(for: typed, emojiSwaps: false, touches: centre(typed)).autocorrect == meant, "\(typed)")
        }
    }
    @Test func aWordTheUserTypesIsNotSecondGuessed() {
        let e = engine()
        var taps = centre("fir"); taps[1].x = 8.48
        // A slip that went unfixed once or twice was learned by accident: it is still fixed.
        e.user.learn("fir"); e.user.learn("fir")
        #expect(e.suggest(for: "fir", emojiSwaps: false, touches: taps).autocorrect == "for")
        // A word the user keeps writing, about as often as the common one, is theirs.
        e.user.learn("fir"); e.user.learn("fir")
        #expect(e.suggest(for: "fir", emojiSwaps: false, touches: taps).autocorrect == nil)
        // And undoing the fix once settles it for good.
        let f = engine()
        f.user.reject(typed: "fir", replacement: "for")
        #expect(f.suggest(for: "fir", emojiSwaps: false, touches: centre("fir")).autocorrect == nil)
    }
    @Test func missedSpacesArePutBack() {
        let e = engine()
        #expect(e.suggest(for: "thequick", emojiSwaps: false).autocorrect == "the quick")
        #expect(e.suggest(for: "havebeen", emojiSwaps: false).autocorrect == "have been")
        #expect(e.suggest(for: "Thankyou", emojiSwaps: false).autocorrect == "Thank you")
        // The space landed on the letter above the space bar.
        #expect(e.suggest(for: "goingbhome", emojiSwaps: false).autocorrect == "going home")
        // Real words are never split.
        for w in ["together", "nowhere", "without", "today", "into"] { #expect(e.suggest(for: w, emojiSwaps: false).autocorrect == nil, "\(w)") }
    }
    @Test func severalMissedSpacesArePutBack() {
        let e = engine()
        #expect(e.suggest(for: "thankyouverymuch", emojiSwaps: false).autocorrect == "thank you very much")
        #expect(e.suggest(for: "seeyouthere", emojiSwaps: false).autocorrect == "see you there")
        #expect(e.suggest(for: "ihavebeenthere", emojiSwaps: false).autocorrect == "I have been there")
        // Two words stay two words.
        #expect(e.suggest(for: "thequick", emojiSwaps: false).autocorrect == "the quick")
    }
    @Test func aDigitFromTheRowAboveIsTheLetterUnderIt() {
        let e = engine()
        #expect(e.numberRowSlip(for: "th3") == "the")
        #expect(e.numberRowSlip(for: "w3re") == "were")
        #expect(e.numberRowSlip(for: "Y9ur") == "Your")
        #expect(e.numberRowSlip(for: "w8th") == "with")
        for w in ["mp3", "co2", "ww2", "h2o", "b2b", "i5", "4th", "2nd", "ps5", "123", "abc123"] { #expect(e.numberRowSlip(for: w) == nil, "\(w)") }
    }
    /// The number row sits on top of the letters: a tap low on a digit while a word is under way is the letter below it.
    @Test func aLowTapOnADigitInsideAWordIsTheLetterUnderIt() {
        let e = engine()
        #expect(e.prefersLetterBelowDigit(run: "th", afterNumber: false, digit: "3", nearness: 0.2))      // "the"
        #expect(e.prefersLetterBelowDigit(run: "w", afterNumber: false, digit: "3", nearness: 0.2))       // "we"
        #expect(e.prefersLetterBelowDigit(run: "Yo", afterNumber: false, digit: "7", nearness: 0.2))      // "you"
        // "th3" is already a digit in the word; the number-row fix at the space deals with it.
        #expect(!e.prefersLetterBelowDigit(run: "th3", afterNumber: false, digit: "4", nearness: 0.9))
        // No word starts "mpq": only right on the border does the letter win over a digit.
        #expect(!e.prefersLetterBelowDigit(run: "mp", afterNumber: false, digit: "1", nearness: 0.2))
        #expect(e.prefersLetterBelowDigit(run: "mp", afterNumber: false, digit: "1", nearness: 0.9))
    }
    @Test func aDigitAtTheStartOfAWordStaysADigitUnlessRightOnTheBorder() {
        let e = engine()
        #expect(!e.prefersLetterBelowDigit(run: "", afterNumber: false, digit: "3", nearness: 0.3))
        #expect(e.prefersLetterBelowDigit(run: "", afterNumber: false, digit: "3", nearness: 0.9))
        // While a number is being typed ("12 3"), the digit is kept even on the border.
        #expect(!e.prefersLetterBelowDigit(run: "", afterNumber: true, digit: "3", nearness: 0.9))
    }
    @Test func aHighTapOnATopRowLetterWhileTypingANumberIsTheDigit() {
        let e = engine()
        #expect(e.prefersDigitAboveLetter(run: "202", letter: "e", nearness: 0.5))
        #expect(!e.prefersDigitAboveLetter(run: "202", letter: "e", nearness: 0.1))
        // Number endings: "5th", "3rd", "10pm" need a tap nearer the border.
        #expect(!e.prefersDigitAboveLetter(run: "5", letter: "t", nearness: 0.5))
        #expect(!e.prefersDigitAboveLetter(run: "3", letter: "r", nearness: 0.5))
        #expect(!e.prefersDigitAboveLetter(run: "10", letter: "p", nearness: 0.5))
        // Letters are never turned into digits inside a word, or at the start of one.
        #expect(!e.prefersDigitAboveLetter(run: "th", letter: "e", nearness: 1))
        #expect(!e.prefersDigitAboveLetter(run: "", letter: "e", nearness: 1))
        #expect(!e.prefersDigitAboveLetter(run: "202", letter: "a", nearness: 1))                         // second row: nothing above
    }
    @Test func lettersStraightAfterANumberAreUnitsNotMistypes() {
        for run in ["5", "10", "2025", "abc3"] { #expect(SuggestionEngine.followsDigit(runBefore: run), "\(run)") }
        for run in ["", "(", "5 ", "five", "3."] { #expect(!SuggestionEngine.followsDigit(runBefore: run), "\(run)") }
    }
    @Test func addressesAreRecognised() {
        for run in ["https://", "http://www.", "www.", "name@", "example.", "src/", "report."] { #expect(SuggestionEngine.insideAddress(runBefore: run), "\(run)") }
        for run in ["", "(", "\"", "...", "-"] { #expect(!SuggestionEngine.insideAddress(runBefore: run), "\(run)") }
    }
    @Test func typingAccuracyHolds() {
        // Every 25th less-common word is hidden from the dictionary but still typed, standing in for names and unknown words.
        var kept: [LexiconEntry] = []
        for (i, e) in Self.lexicon.entries.sorted(by: { $0.frequency > $1.frequency }).enumerated() where !(i > 3000 && i % 25 == 0) { kept.append(e) }
        let sentences = TypingSimulator.sentences(lexicon: Self.lexicon, nextWords: Self.next, count: 120)
        func rate(_ tune: (inout SuggestionEngine.Tuning) -> Void) -> Double {
            let e = SuggestionEngine(lexicon: Lexicon(entries: kept), nextWords: Self.next); tune(&e.tuning)
            return TypingSimulator(engine: e).run(sentences: sentences).errorRate
        }
        let before = rate { $0.spatial = false; $0.split = false; $0.rareWordRatio = 0; $0.twoLetter = false }
        let now = rate { _ in }
        #expect(now < before * 0.7, "now \(now), adjacency-only \(before)")
        #expect(now < 0.035, "word error rate \(now)")
    }
}
