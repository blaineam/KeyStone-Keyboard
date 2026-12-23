// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

public struct Suggestion: Equatable, Sendable {
    public enum Kind: Sendable { case typed, word, correction, emoji, shortcode }
    public let text: String
    public let kind: Kind
    public init(_ text: String, _ kind: Kind) { self.text = text; self.kind = kind }
}

public struct SuggestionResult: Equatable, Sendable {
    public var slots: [Suggestion] = []
    public init(slots: [Suggestion] = [], autocorrect: String? = nil) { self.slots = slots; self.autocorrect = autocorrect }
    /// What a space/punctuation should replace the typed token with, if anything.
    public var autocorrect: String?
}

/// Where a finger landed, in key units: x in key widths (0...10), y in rows with the top letter row spanning 0...1.
public struct TouchPoint: Equatable, Sendable {
    public var x: Double, y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// Completions, corrections, emoji swaps and shortcodes for the word being typed. All on device.
public final class SuggestionEngine: @unchecked Sendable {
    /// The knobs of the typing model. The defaults are the values the typing simulator scored best (see TypingSimulator).
    public struct Tuning: Sendable {
        /// Use where each finger landed: a tap near the border of two keys is cheap to read as either letter.
        public var spatial = true
        /// Fix a real but rare word when the taps were ambiguous and a far more common word fits them ("fir" to "for").
        public var rareWordRatio: Double = 50       // 0 = off; otherwise how many times more common the other word must be
        /// How far the taps may be from the common word's letters, and how much further for each tenfold it is more common.
        public var rareWordMaxCost: Double = 0.6
        /// How much further the taps may be from the common word for each ten times more lopsided the pair is. At about 1500
        /// times ("fir" and "for") a tap square on the neighbouring key is still read as the common word.
        public var rareCostPerDecade: Double = 0.28
        public var rareCostCeiling: Double = 1.1
        public var squareTapRatio: Double = 500
        /// A common word that usually follows the previous word counts this many times more common ("in ny" reads "in my").
        public var contextLift: Double = 30
        /// What a tap square on the neighbouring key costs to read as the key beside it (a tap on the border costs 0.35).
        public var squareSlipCost: Double = 0.7
        /// How much a word's commonness counts against how far the taps are from it.
        public var frequencyWeight: Double = 0.26
        /// What a word earns for being the typed letters plus exactly one more.
        public var droppedLetterBonus: Double = 0.4
        /// What it costs to drop a typed letter that is neither a double press nor beside the letters around it.
        public var strayLetterCost: Double = 1.1
        /// What a word pays for starting with the key beside the first tap, when the taps are known.
        public var firstLetterPenalty: Double = 0.2
        /// The word list is counted from web pages and books, which under-use the words people type to each other.
        public var personalLift: Double = 6
        /// Two-letter entries that are abbreviations or fragments, not words people type ("ny", "ne"), count this much rarer.
        public var fragmentPenalty: Double = 30
        public var rareSameLength = true
        /// Correct unknown two-letter words too ("tk" to "to") when the taps are known.
        public var twoLetter = true
        /// Put back a space that was missed ("thequick"), or that landed on the letter above the space bar ("thebquick").
        public var split = true
        /// A tap this close to the border of a neighbouring letter (share of the key's width) can be given to the neighbour.
        public var neighbourZone: Double = 0.22
        /// How many times more likely the neighbour must be: at the zone's inner edge, and right on the border.
        public var neighbourRatioFar: Double = 12, neighbourRatioNear: Double = 4
        /// The number row sits right on top of the letters. A tap in the lower part of a digit key (share of the row's height) can
        /// be given to the letter under it, and a tap in the upper part of a top-row letter to the digit above it.
        public var digitZone: Double = 0.45, letterTopZone: Double = 0.30
        /// Where no word is under way, the lower edge of a digit key becomes a letter only when this close to the border (0...1).
        public var digitStartNearness: Double = 0.6
        public init() {}
    }
    public var tuning = Tuning()

    public let lexicon: Lexicon
    public var user: UserLexicon
    public let emoji: EmojiIndex?
    /// The gender to suggest for emoji the user has not picked one for yet. What they pick always goes first.
    public var emojiGender: EmojiGender = .neutral
    /// Proper capitalisation, contractions and the user's text replacements.
    public var proper: ProperForms
    /// Which words usually follow a word, for predictions after a space.
    public let nextWords: NextWords

    public init(lexicon: Lexicon, user: UserLexicon = UserLexicon(), emoji: EmojiIndex? = nil, proper: ProperForms = ProperForms(),
                nextWords: NextWords = NextWords()) {
        self.lexicon = lexicon; self.user = user; self.emoji = emoji; self.proper = proper; self.nextWords = nextWords
    }

    /// The capitalised form of a word: from the shipped table, or the way the user keeps writing it.
    func form(for lower: String) -> String? {
        if let p = proper[lower], ProperForms.key(for: p) == lower { return p }
        return user.preferredForm(for: lower, strict: lexicon.contains(lower))
    }

    // MARK: Learning and prediction

    /// The user picked an emoji themselves, so its gender is the one to suggest from now on. Emoji without a gender teach nothing.
    public func observe(pickedEmoji e: String) {
        if let g = emoji?.gender(of: e) { user.notePick(family: g.family, gender: g.gender) }
    }
    /// What the user picked for this family, else the setting. Neutral from the setting changes nothing: it is what the list starts with.
    func wantedGender(family: String) -> EmojiGender? {
        user.pickedGender(family: family) ?? (emojiGender == .neutral ? nil : emojiGender)
    }
    /// Starts from the emoji already used: a woman or a man among them was chosen, while a neutral one may only have been accepted.
    public func learnGenders(fromRecents recents: [String]) {
        for e in recents.reversed() where emoji?.gender(of: e).map({ $0.gender != .neutral }) ?? false { observe(pickedEmoji: e) }
    }

    /// The word before the one being typed, and whether a new sentence starts here. `text` is everything before the current word.
    public static func context(before text: String) -> (previous: String?, sentenceStart: Bool) {
        var t = Substring(text)
        while t.last == " " { t.removeLast() }
        guard let last = t.last else { return (nil, true) }
        if ".!?\n".contains(last) { return (nil, true) }
        var word: [Character] = []
        for ch in t.reversed() {
            if ch.isLetter || ch == "'" { word.append(ch) } else if ch == "’" { word.append("'") } else { break }
        }
        return (word.isEmpty ? nil : String(word.reversed()).lowercased(), false)
    }

    /// Call when a word is finished. `byHand` is true when the user typed every letter (so its capitals are their choice).
    public func observe(word: String, before: String, byHand: Bool) {
        let w = word.replacingOccurrences(of: "’", with: "'")
        let ctx = Self.context(before: before)
        user.learn(w)
        if byHand { user.noteCase(of: w, sentenceStart: ctx.sentenceStart) }
        if let p = ctx.previous { user.notePair(previous: p, next: w) }
    }

    /// Likely next words after a finished word: the user's own habits first, then general English.
    public func predictions(before: String, capitalise: Bool = false, limit: Int = 3) -> [String] {
        guard let prev = Self.context(before: before).previous else { return [] }
        var seen = Set<String>(), out: [String] = []
        for w in user.next(after: prev) + nextWords.next(after: prev) where seen.insert(w).inserted {
            out.append(display(w, like: capitalise ? "Aa" : "a"))
            if out.count == limit { break }
        }
        return out
    }

    /// How a dictionary word should be written given what was typed: its proper form when it has one ("iPhone", "Monday"),
    /// otherwise the word in the typed word's case.
    public func display(_ word: String, like typed: String) -> String {
        if let p = form(for: word.lowercased()) { return Self.applyCase(p, like: typed) }
        return Self.matchCase(word, like: typed)
    }

    /// The fixed replacement for a typed word, if it has one and the user has not undone it before. Words typed in capitals
    /// are left alone.
    func properReplacement(for token: String) -> String? {
        let lower = token.lowercased()
        guard let p = proper[lower] ?? user.preferredForm(for: lower, strict: lexicon.contains(lower)) else { return nil }
        if token.count > 1, token == token.uppercased(), token != lower { return nil }
        let out = Self.applyCase(p, like: token)
        return out == token || user.isRejected(typed: lower, replacement: p) ? nil : out
    }

    /// Forms with their own capitals are used as written; all-lowercase ones ("don't") follow the typed word's case.
    static func applyCase(_ form: String, like typed: String) -> String {
        form == form.lowercased() ? matchCase(form, like: typed) : form
    }

    /// A tap that lands near the edge between two keys is ambiguous. Given the letters already typed in the word, says whether the
    /// neighbouring letter should be used instead of the touched one. `nearness` runs from 0 (edge of the ambiguous zone) to 1
    /// (right on the boundary): the closer to the boundary, the less evidence is needed. Reads only the fixed dictionary, so it
    /// is safe to call from the touch handler without a lock.
    public func prefersNeighbour(prefix: String, touched: Character, neighbour: Character, nearness: Double) -> Bool {
        let p = prefix.lowercased()
        guard !p.isEmpty, p.allSatisfy({ $0.isLetter && $0.isASCII }) else { return false }
        let wt = lexicon.prefixWeight(p + String(touched).lowercased())
        let wn = lexicon.prefixWeight(p + String(neighbour).lowercased())
        guard wn > 0 else { return false }
        if wt == 0 { return true }                                   // the touched letter leads to no word at all
        let ratio = tuning.neighbourRatioFar - (tuning.neighbourRatioFar - tuning.neighbourRatioNear) * min(max(nearness, 0), 1)
        return wn > wt * ratio
    }

    public static let letterBelowDigit: [Character: Character] = ["1": "q", "2": "w", "3": "e", "4": "r", "5": "t", "6": "y", "7": "u", "8": "i", "9": "o", "0": "p"]
    public static let digitAboveLetter: [Character: Character] = Dictionary(uniqueKeysWithValues: letterBelowDigit.map { ($1, $0) })

    /// A tap in the lower part of a digit key, where the letter under it is just below. `run` is the letters and digits typed since
    /// the last space or punctuation; `afterNumber` is true when the word before was a number. A digit in the middle of a word is
    /// almost never meant, so with letters already typed the letter wins whenever it can continue a word (and, right on the
    /// border, even when it cannot: a name). At the start of a word a digit stays a digit unless the tap is right on the border
    /// and no number is being typed. Reads only the fixed dictionary, so it is safe to call from the touch handler.
    public func prefersLetterBelowDigit(run: String, afterNumber: Bool, digit: Character, nearness: Double) -> Bool {
        guard let below = Self.letterBelowDigit[digit] else { return false }
        let p = run.lowercased()
        if p.isEmpty { return !afterNumber && nearness >= tuning.digitStartNearness }
        guard p.allSatisfy({ $0.isLetter && $0.isASCII }) else { return false }          // "th3" is already a number-row slip
        if lexicon.prefixWeight(p + String(below)) > 0 { return true }
        return nearness >= tuning.digitStartNearness
    }

    /// The other way: a tap in the upper part of a top-row letter while a number is being typed ("2025" then a tap on the top edge of
    /// the key under 3). The letters that start a number's ending ("5th", "3rd", "10pm") need a tap nearer the border.
    public func prefersDigitAboveLetter(run: String, letter: Character, nearness: Double) -> Bool {
        guard Self.digitAboveLetter[Character(letter.lowercased())] != nil else { return false }
        guard !run.isEmpty, run.allSatisfy({ $0.isNumber && $0.isASCII }) else { return false }
        return nearness >= (["t", "r", "p"].contains(Character(letter.lowercased())) ? 0.75 : 0.35)
    }

    /// True when a letter run follows a digit with no space ("5mins", "10pts", "3rd"): units and endings typed on purpose.
    public static func followsDigit(runBefore: String) -> Bool { runBefore.last?.isNumber == true }

    public func isKnown(_ word: String) -> Bool { lexicon.contains(word) || user.knows(word) }

    /// `previous` is the word before the one being typed; words that usually follow it rank higher.
    /// `touches` are where the finger landed for each character of `token`, when the keyboard knows (same count as the token).
    public func suggest(for token: String, emojiSwaps: Bool = true, after previous: String? = nil, touches: [TouchPoint]? = nil) -> SuggestionResult {
        guard !token.isEmpty else { return SuggestionResult() }
        let touches = tuning.spatial && touches?.count == token.count ? touches : nil
        if token.hasPrefix(":"), token.count >= 3, let emoji {
            var hits = emoji.search(prefix: token, limit: 24)
            // The gender the user goes by comes first; the others stay beside it.
            if let first = hits.first, let own = emoji.gender(of: first.emoji), let want = wantedGender(family: own.family),
               let i = hits.firstIndex(where: { emoji.gender(of: $0.emoji).map { $0.family == own.family && $0.gender == want } ?? false }) {
                hits.insert(hits.remove(at: i), at: 0)
            }
            return SuggestionResult(slots: hits.prefix(3).map { Suggestion($0.emoji, .shortcode) }, autocorrect: nil)
        }
        let lower = token.lowercased()
        let known = isKnown(lower)
        let follows = previous.map { user.next(after: $0) + nextWords.next(after: $0) } ?? []
        var weight: [String: Double] = [:]
        for e in lexicon.completions(prefix: lower, limit: 5) { weight[e.word] = e.frequency }
        // Words the user types often outrank equally common words they never use.
        for (w, c) in user.counts where w.hasPrefix(lower) && w != lower {
            if let f = lexicon.frequency(of: w) { weight[w] = Self.boosted(f, uses: c) } else if c >= 2 { weight[w] = Self.boosted(0, uses: c) }
        }
        for w in follows where w.hasPrefix(lower) && w != lower {
            weight[w] = (weight[w] ?? Self.boosted(lexicon.frequency(of: w) ?? 1, uses: user.count(w))) * 30
        }
        let comps = weight.map { LexiconEntry(word: $0.key, frequency: $0.value) }.sorted { ($0.frequency, $1.word) > ($1.frequency, $0.word) }

        var slots: [Suggestion] = []
        var auto: String?
        if let fixed = properReplacement(for: token) {
            auto = fixed
            slots = [Suggestion(token, .typed), Suggestion(fixed, .correction)]
            if let n = comps.first(where: { display($0.word, like: token) != fixed }) { slots.append(Suggestion(display(n.word, like: token), .word)) }
        } else if !known, let habit = user.habit(for: lower), !user.isRejected(typed: lower, replacement: habit) {
            // A slip the user has already let the keyboard fix twice is fixed without second-guessing.
            let cased = display(habit, like: token)
            auto = cased
            slots = [Suggestion(token, .typed), Suggestion(cased, .correction)]
            if let n = comps.first(where: { $0.word != habit }) { slots.append(Suggestion(display(n.word, like: token), .word)) }
        } else if !known, token.count >= (tuning.twoLetter && touches != nil ? 2 : 3), let (c, cost) = correctionWithCost(for: lower, follows: Set(follows), touches: touches), !user.isRejected(typed: lower, replacement: c) {
            let cased = display(c, like: token)
            if cost <= (token.count >= 7 ? 1.6 : (token.count == 2 ? 0.9 : 1.25)) { auto = cased }      // long words can absorb two slips
            // Two words run together read better as two words than as a far-fetched single one.
            if auto == nil || cost > 1.0, tuning.split, let two = splitCorrection(for: lower), !user.isRejected(typed: lower, replacement: two) {
                let casedTwo = Self.matchCase(two, like: token.first?.isUppercase == true ? "Aa" : "a")
                if auto == nil { auto = casedTwo; slots = [Suggestion(token, .typed), Suggestion(casedTwo, .correction), Suggestion(cased, .word)] }
                else { slots = [Suggestion(token, .typed), Suggestion(cased, .correction), Suggestion(casedTwo, .word)] }
            } else {
                slots = [Suggestion(token, .typed), Suggestion(cased, .correction)]
                if let n = comps.first(where: { $0.word != c }) { slots.append(Suggestion(display(n.word, like: token), .word)) }
            }
        } else if !known, tuning.split, let two = splitCorrection(for: lower), !user.isRejected(typed: lower, replacement: two) {
            let casedTwo = Self.matchCase(two, like: token.first?.isUppercase == true ? "Aa" : "a")
            auto = casedTwo
            slots = [Suggestion(token, .typed), Suggestion(casedTwo, .correction)]
            if let n = comps.first { slots.append(Suggestion(display(n.word, like: token), .word)) }
        } else if known, tuning.rareWordRatio > 0, let touches, token.count >= 2, proper[lower] == nil,
                  let listed = lexicon.frequency(of: lower),
                  let (c, cost) = correctionWithCost(for: lower, follows: Set(follows), touches: touches, sameLength: tuning.rareSameLength),
                  let theirs = lexicon.frequency(of: c), !user.isRejected(typed: lower, replacement: c),
                  // A slip that went unfixed is learned like any word, so a few uses do not prove the rare word was meant:
                  // it has to be a word the user writes about as often as the common one.
                  !(user.count(lower) >= 3 && user.count(lower) * 4 >= user.count(c)),
                  case let mine = listed / (Self.isFragment(lower) ? tuning.fragmentPenalty : 1),
                  // The sentence so far: the common word usually follows the previous word and the typed one does not.
                  case let lift = follows.contains(c) && !follows.contains(lower) ? tuning.contextLift : 1,
                  case let ratio = theirs * lift / mine, ratio >= tuning.rareWordRatio,
                  // Taps square on their keys spell an everyday word on purpose ("on", "thus", "gas"): only a word that is hardly
                  // ever typed gives way then, whatever came before it.
                  cost <= tuning.rareWordMaxCost || theirs / mine >= tuning.squareTapRatio,
                  // The more lopsided the two words are, the less the taps have to point at the common one.
                  cost <= min(tuning.rareWordMaxCost + tuning.rareCostPerDecade * log10(ratio / tuning.rareWordRatio), tuning.rareCostCeiling) {
            let cased = display(c, like: token)
            auto = cased
            slots = [Suggestion(token, .typed), Suggestion(cased, .correction)]
            if let n = comps.first(where: { $0.word != c }) { slots.append(Suggestion(display(n.word, like: token), .word)) }
        } else {
            slots = [Suggestion(token, .typed)]
            for c in comps.prefix(2) { slots.append(Suggestion(display(c.word, like: token), .word)) }
        }
        if emojiSwaps, let emoji, let first = emoji.suggest(forWord: lower, limit: 1).first {
            let hit = emoji.suited(first, word: lower, wanted: wantedGender(family:))
            if slots.count >= 3 { slots[2] = Suggestion(hit.emoji, .emoji) } else { slots.append(Suggestion(hit.emoji, .emoji)) }
        }
        return SuggestionResult(slots: slots, autocorrect: auto)
    }

    /// Two-letter words people really type. Every other two-letter entry in the word list is an abbreviation or a fragment.
    static let twoLetterWords: Set<String> = ["of", "to", "in", "is", "it", "as", "be", "by", "on", "he", "or", "at", "an", "we", "if", "so",
        "no", "do", "my", "up", "me", "us", "go", "am", "oh", "ok", "hi", "ha", "ah", "yo", "tv", "id", "pm", "ad", "ex", "uh", "um", "eh", "ya", "mr", "ms", "dr", "vs"]
    static let personalWords: Set<String> = ["i", "me", "my", "you", "your", "we", "us", "our", "am"]
    static func isFragment(_ lower: String) -> Bool { lower.count == 2 && !twoLetterWords.contains(lower) }

    /// A word's frequency raised by how often the user has typed it.
    static func boosted(_ frequency: Double, uses: Int) -> Double {
        frequency * Double(1 + uses) + (uses >= 2 ? 1e8 * Double(uses) : 0)
    }

    static func matchCase(_ word: String, like typed: String) -> String {
        if typed.count > 1, typed == typed.uppercased(), typed != typed.lowercased() { return word.uppercased() }
        if let f = typed.first, f.isUppercase { return word.prefix(1).uppercased() + word.dropFirst() }
        return word
    }

    // MARK: Correction

    /// Best in-lexicon word within a small weighted edit distance, favouring frequent words and
    /// keyboard-adjacent mistakes. nil when nothing is close enough.
    public func correction(for typed: String) -> String? { correctionWithCost(for: typed)?.word }

    /// Two dictionary words that `typed` is when a space is put back: either a space that was never typed ("thequick"), or one
    /// that landed on a letter of the row above the space bar ("thebquick"). Both halves must be common words.
    public func splitCorrection(for typed: String) -> String? {
        let t = Array(typed.utf8), n = t.count
        guard n >= 4, n <= 48, t.allSatisfy({ ($0 >= 97 && $0 <= 122) || $0 == 39 }) else { return nil }
        // Each word scores the log of how likely it is, so two words beat three unless the three are a much better reading.
        func part(_ bytes: ArraySlice<UInt8>) -> (String, Double)? {
            let w = String(decoding: bytes, as: UTF8.self)
            if w == "a" || w == "i" { return (w, log(1e9 / 5e11)) }
            guard bytes.count >= 2, let f = lexicon.frequency(of: w), f >= (bytes.count <= 3 ? 2e7 : 2e6) else { return nil }
            return (w, log(f / 5e11))
        }
        let aboveSpace: Set<UInt8> = [99, 118, 98, 110, 109]      // c v b n m
        let most = 4
        // best[i][k]: the likeliest way to read the first i letters as k words.
        var best = [[(text: String, score: Double)?]](repeating: [(text: String, score: Double)?](repeating: nil, count: most + 1), count: n + 1)
        best[0][0] = ("", 0)
        for i in 1...n {
            for j in max(0, i - 16)..<i {
                for k in 0..<most {
                    guard let lead = best[j][k] else { continue }
                    func offer(_ from: Int, _ penalty: Double) {
                        guard from < i, let (w, f) = part(t[from..<i]) else { return }
                        let score = lead.score + f - penalty
                        if best[i][k + 1] == nil || score > best[i][k + 1]!.score { best[i][k + 1] = (lead.text.isEmpty ? w : lead.text + " " + w, score) }
                    }
                    offer(j, 0)
                    // The space landed on a letter above the space bar.
                    if k >= 1, aboveSpace.contains(t[j]) { offer(j + 1, 1.5) }
                }
            }
        }
        guard let text = (2...most).compactMap({ best[n][$0] }).max(by: { $0.score < $1.score })?.text else { return nil }
        return text.split(separator: " ").map { $0 == "i" ? "I" : String($0) }.joined(separator: " ")
    }

    /// The number row sits right above the top letters. A word with a digit in it, where the letter under that digit makes a
    /// common word ("th3" is "the", "w3re" is "were"), was a finger that went one row too high.
    public func numberRowSlip(for typed: String) -> String? {
        let lower = typed.lowercased()
        let below: [Character: Character] = ["1": "q", "2": "w", "3": "e", "4": "r", "5": "t", "6": "y", "7": "u", "8": "i", "9": "o", "0": "p"]
        let digits = lower.filter { below[$0] != nil }.count, letters = lower.count - digits
        guard digits >= 1, letters >= 2, digits <= letters, lower.allSatisfy({ below[$0] != nil || ($0 >= "a" && $0 <= "z") }),
              !["co2", "ww2", "ww1"].contains(lower), !user.knows(lower) else { return nil }
        let word = String(lower.map { below[$0] ?? $0 })
        guard let f = lexicon.frequency(of: word), f >= 2e6, !user.isRejected(typed: lower, replacement: word) else { return nil }
        return display(word, like: typed.first?.isUppercase == true ? "Aa" : "a")
    }

    /// The endings of web addresses. A word followed by a full stop and one of these is a site's name, not a sentence.
    public static let domainEndings: Set<String> = ["com", "org", "net", "edu", "gov", "io", "co", "app", "dev", "ai", "me", "us", "uk", "ca", "de",
        "fr", "info", "biz", "tv", "fm", "ly", "gg", "xyz", "church", "online", "site", "store", "tech", "blog", "news", "live", "shop", "dog"]
    /// True when the text right before a word (no space between) shows the word is part of a web or mail address, a path or
    /// a file name: after "https://", "www.", "name@", or a full stop that follows a letter.
    public static func insideAddress(runBefore: String) -> Bool {
        if runBefore.isEmpty { return false }
        if runBefore.contains("://") || runBefore.contains("@") || runBefore.lowercased().hasPrefix("www.") || runBefore.contains("/") { return true }
        if runBefore.last == ".", let c = runBefore.dropLast().last, c.isLetter || c.isNumber { return true }
        return false
    }

    public func correctionWithCost(for typed: String, follows: Set<String> = [], touches: [TouchPoint]? = nil, sameLength: Bool = false) -> (word: String, cost: Double)? {
        let t = Array(typed.utf8)
        let touches = touches?.count == t.count ? touches : nil
        guard t.allSatisfy({ ($0 >= 97 && $0 <= 122) || $0 == 39 }), t.count >= 2, let first = t.first(where: { $0 != 39 }) else { return nil }
        var firsts: [UInt8] = [first]
        for (ch, _) in KeyGeometry.centers where Self.adjacent(Character(UnicodeScalar(first)), ch) { firsts.append(ch.asciiValue!) }
        // Swapping the first two letters ("hte") starts the word with the second typed letter.
        let swapped: UInt8? = t.count >= 2 && t[1] != 39 && !firsts.contains(t[1]) ? t[1] : nil
        if let swapped { firsts.append(swapped) }
        var best: (word: String, score: Double, cost: Double)?
        let slope = (tuning.squareSlipCost - 0.35) / 0.5, fw = tuning.frequencyWeight, drop = tuning.droppedLetterBonus
        let stray = tuning.strayLetterCost, firstPenalty = touches != nil ? tuning.firstLetterPenalty : 0.5, personal = tuning.personalLift
        var scratch = [Double](repeating: 0, count: 3 * 40)
        for f in firsts {
            for idx in lexicon.entriesWith(firstLetter: f) {
                let e = lexicon.entries[Int(idx)]
                let w = Array(e.word.utf8)
                if abs(w.count - t.count) > (sameLength ? 0 : 2) || e.word == typed { continue }
                if f == swapped, !(w.count >= 2 && w[1] == first) { continue }      // only real first-two-letter swaps
                guard let cost = Self.editCost(t, w, limit: 1.75, scratch: &scratch, touches: touches, slope: slope, stray: stray) else { continue }
                var score = cost * 2.2 - log(Self.boosted(e.frequency, uses: user.counts[e.word] ?? 0) * (Self.personalWords.contains(e.word) ? personal : 1)) * fw
                if w.last == t.last { score -= 0.35 }
                if w.count == t.count + 1, Self.isSubsequence(t, w) { score -= drop }        // exactly one letter missing: a dropped key press
                if f != first, f != swapped { score += firstPenalty }
                if follows.contains(e.word) { score -= 0.4 }                                // it usually follows the previous word
                if best == nil || score < best!.score { best = (e.word, score, cost) }
            }
        }
        if sameLength { return best.map { ($0.word, $0.cost) } }
        // Words the user taught the keyboard are candidates too.
        for (word, uses) in user.counts where uses >= 2 && word != typed {
            let w = Array(word.utf8)
            guard let wf = w.first, firsts.contains(wf), abs(w.count - t.count) <= 2, w.allSatisfy({ ($0 >= 97 && $0 <= 122) || $0 == 39 }) else { continue }
            if wf == swapped, !(w.count >= 2 && w[1] == first) { continue }
            guard let cost = Self.editCost(t, w, limit: 1.75, scratch: &scratch, touches: touches, slope: slope, stray: stray), !lexicon.contains(word) else { continue }
            var score = cost * 2.2 - log(Self.boosted(0, uses: uses)) * fw
            if w.last == t.last { score -= 0.35 }
            if w.count == t.count + 1, Self.isSubsequence(t, w) { score -= drop }
            if wf != first, wf != swapped { score += firstPenalty }
            if follows.contains(word) { score -= 0.4 }
            if best == nil || score < best!.score { best = (word, score, cost) }
        }
        // A dropped FIRST letter can't be found by the first-letter scan above, so try each letter in front of what was typed.
        if t.allSatisfy({ $0 != 39 }) {
            for L in UInt8(97)...UInt8(122) {
                let cand = String(UnicodeScalar(L)) + typed
                guard let f = lexicon.frequency(of: cand) else { continue }
                let score = 0.7 * 2.2 - log(f) * fw - drop - (cand.utf8.last == t.last ? 0.35 : 0)
                if best == nil || score < best!.score { best = (cand, score, 0.7) }
            }
        }
        return best.map { ($0.word, $0.cost) }
    }

    static func isSubsequence(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        var i = 0
        for c in b where i < a.count && a[i] == c { i += 1 }
        return i == a.count
    }

    /// 128x128 lookup of "keys that touch" so the edit-distance inner loop does no dictionary or Character work.
    private static let adjTable: [Bool] = {
        var t = [Bool](repeating: false, count: 128 * 128)
        for (a, p) in KeyGeometry.centers { for (b, q) in KeyGeometry.centers where a != b && KeyGeometry.distance(p, q) <= 1.15 {
            t[Int(a.asciiValue!) * 128 + Int(b.asciiValue!)] = true
        } }
        return t
    }()

    static func adjacent(_ a: Character, _ b: Character) -> Bool {
        guard a != b, let p = KeyGeometry.centers[a], let q = KeyGeometry.centers[b] else { return false }
        return KeyGeometry.distance(p, q) <= 1.15
    }

    /// Key centres by ASCII code, for the touch-aware substitution cost. x < 0 marks "not a letter key".
    private static let centerTable: [(x: Double, y: Double)] = {
        var t = [(x: Double, y: Double)](repeating: (-1, -1), count: 128)
        for (ch, p) in KeyGeometry.centers { t[Int(ch.asciiValue!)] = p }
        return t
    }()
    /// What it costs to read the tap at `touch` as the letter `b`. A tap on the border between two keys could be either (cheap);
    /// a tap in the middle of a key was almost certainly meant for that key (as dear as any other wrong letter).
    static func touchCost(_ touch: TouchPoint, _ b: UInt8, slope: Double = 1.3) -> Double {
        guard b < 128 else { return 1.15 }
        let c = centerTable[Int(b)]
        guard c.x >= 0 else { return 1.15 }
        let d = hypot(touch.x - c.x, (touch.y - c.y) * 1.2)       // rows are taller than keys are wide
        return min(max(0.35 + slope * (d - 0.5), 0.3), 1.15)
    }

    /// Weighted Damerau-Levenshtein over ASCII bytes with an early exit. Scratch rows are reused across calls.
    static func editCost(_ a: [UInt8], _ b: [UInt8], limit: Double, scratch: inout [Double], touches: [TouchPoint]? = nil, slope: Double = 1.3, stray: Double = 0.85) -> Double? {
        let n = a.count, m = b.count, w = m + 1
        if scratch.count < 3 * w { scratch = [Double](repeating: 0, count: 3 * w) }
        return scratch.withUnsafeMutableBufferPointer { buf -> Double? in
            var prev2 = 0, prev = w, cur = 2 * w
            // A letter the dictionary word has but the typed text lacks is the usual shape of a key press that never arrived, so
            // restoring it is cheaper than removing a letter that was typed.
            func restore(_ c: UInt8) -> Double { c == 39 ? 0.25 : 0.7 }
            buf[prev] = 0
            for j in 1...m { buf[prev + j] = buf[prev + j - 1] + restore(b[j - 1]) }
            for i in 1...n {
                // An extra letter is usually a second press of the same key or a brush of the key beside the one before or after it.
                // A letter that is neither was meant, so dropping it costs more.
                let ai0 = a[i - 1]
                func beside(_ k: Int) -> Bool { a.indices.contains(k) && (a[k] == ai0 || (ai0 < 128 && a[k] < 128 && adjTable[Int(ai0) * 128 + Int(a[k])])) }
                let extra = ai0 == 39 ? 0.25 : (beside(i - 2) || beside(i) ? 0.85 : stray)
                buf[cur] = buf[prev] + extra
                var rowMin = buf[cur]
                let ai = a[i - 1]
                for j in 1...m {
                    let bj = b[j - 1]
                    let sub: Double = ai == bj ? 0 : (touches != nil ? touchCost(touches![i - 1], bj, slope: slope) : (ai < 128 && bj < 128 && adjTable[Int(ai) * 128 + Int(bj)] ? 0.95 : 1.15))
                    var v = min(buf[prev + j - 1] + sub, buf[prev + j] + extra, buf[cur + j - 1] + restore(bj))
                    if i > 1, j > 1, ai == b[j - 2], a[i - 2] == bj { v = min(v, buf[prev2 + j - 2] + 0.55) }
                    buf[cur + j] = v
                    if v < rowMin { rowMin = v }
                }
                if rowMin > limit { return nil }
                (prev2, prev, cur) = (prev, cur, prev2)
            }
            let r = buf[prev + m]
            return r <= limit ? r : nil
        }
    }
}
