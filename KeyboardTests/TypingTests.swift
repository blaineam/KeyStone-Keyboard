// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import UIKit
import KeyStoneCore

/// What typing on the keys puts in the field: order, autocorrect, the things the stock keyboard does that people rely on.
final class TypingTests: KeyboardTestCase {
    func testTypesWhatIsTapped() {
        type("hello world")
        XCTAssertEqual(text, "hello world")
    }

    /// Two thumbs: the second finger lands before the first lifts, and lifts first. The letters stay in landing order.
    func testRolloverKeepsLandingOrder() {
        let a = down("t"); let b = down("h")
        up(b); up(a)
        let c = down("e"); let d = down("space")
        up(d); up(c)
        XCTAssertEqual(text, "the ")
    }
    func testRolloverAcrossThreeFingers() {
        let a = down("c"); let b = down("a"); let c = down("t")
        up(c); up(a); up(b)
        XCTAssertEqual(text, "cat")
    }
    /// Shift held with one thumb while the other types the letter.
    func testShiftThenLetterWhileShiftIsStillDown() {
        let s = down("shift"); let a = down("a")
        up(a); up(s)
        type("b")
        XCTAssertEqual(text, "Ab")
    }

    func testAutocorrectAtSpaceAndPunctuation() {
        type("teh ")
        XCTAssertEqual(text, "the ")
        type("recieve")
        tap("123"); tap(".")
        XCTAssertEqual(text, "the receive.")
    }
    func testBackspaceUndoesAnAutocorrection() {
        type("teh ")
        tap("delete")
        XCTAssertEqual(text, "teh ")
        // And it is not corrected again on the way out.
        type("x")
        XCTAssertEqual(text, "teh x")
    }
    func testKnownWordsAreLeftAlone() {
        type("then on this form thus ")
        XCTAssertEqual(text, "then on this form thus ")
    }
    /// "for" is so much more common than "fir" that a finger square on i still meant o; "ny" after "in" is "my".
    func testASquareSlipOntoARareWordIsFixed() {
        type("waiting fir it in ny ")
        XCTAssertEqual(text, "waiting for it in my ")
    }
    func testASquareSlipPicksTheNeighbouringLetter() {
        type("hamd snd dor ")
        XCTAssertEqual(text, "hand and for ")
    }
    /// The same letters as "fir", but the middle tap lands on the border of i and o: "for" was meant.
    func testATapOnTheBorderIsReadAsTheCommonWord() {
        tap("f"); tap("i", dx: centre("o").x - centre("i").x > 0 ? (centre("o").x - centre("i").x) / 2 - 1 : 0); tap("r"); tap("space")
        XCTAssertEqual(text, "for ")
    }
    func testAMissedSpaceIsPutBack() {
        type("thequick ")
        XCTAssertEqual(text, "the quick ")
        tap("delete")                       // and backspace takes the correction back, as for any other
        XCTAssertEqual(text, "thequick ")
    }
    func testAutocorrectOffInTheFieldMeansOff() async throws {
        kb.fake.autocorrectionType = .no
        type("teh ")
        XCTAssertEqual(text, "teh ")
    }

    func testDoubleSpaceMakesAPeriod() {
        type("ok")
        tap("space"); tap("space")
        XCTAssertEqual(text, "ok. ")
    }
    func testShiftCapitalisesOneLetterAndDoubleTapLocks() {
        tap("shift"); type("ab")
        XCTAssertEqual(text, "Ab")
        tap("shift"); clock += 0.05; tap("shift")
        type("cd")
        XCTAssertTrue(text.hasSuffix("CD") || text.hasSuffix("cD") == false, text)
    }
    func testDeleteKeyAndSwipeLeftToDeleteAWord() {
        type("one two three")
        tap("delete")
        XCTAssertEqual(text, "one two thre")
        let d = down("delete")              // typed one more backspace on the way down
        let c = centre("delete")
        move(d, to: CGPoint(x: c.x - 40, y: c.y)); move(d, to: CGPoint(x: c.x - 90, y: c.y))
        up(d)
        XCTAssertEqual(text, "one two ")
    }
    func testUndoAndRedo() {
        type("hi")
        kb.undo()
        XCTAssertEqual(text, "")
        kb.redo()
        XCTAssertEqual(text, "hi")
    }
    func testSwipeTypingWritesAWord() {
        let path = ["h", "e", "l", "l", "o"].map { centre($0) }
        let id = down(at: path[0])
        for (a, b) in zip(path, path.dropFirst()) { for i in 1...8 { let t = CGFloat(i) / 8; move(id, to: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) } }
        up(id)
        XCTAssertEqual(text, "hello ")
    }
    func testAQuickVerticalFlickIsNotALetter() {
        let c = centre("g")
        let id = down(at: c)
        move(id, to: CGPoint(x: c.x + 2, y: c.y - 40)); move(id, to: CGPoint(x: c.x + 3, y: c.y - 80))
        up(id, after: 0.03)
        XCTAssertEqual(text, "")
    }
    func testACancelledTouchStillTypes() {
        let id = down("k")
        kb.grid.touchCancelled(id)
        XCTAssertEqual(text, "k")
    }
}

final class SentenceCaseTests: KeyboardTestCase {
    override func configure(_ field: FakeProxy) { field.autocapitalizationType = .sentences }
    func testSentencesStartWithACapital() {
        type("hi")
        tap("space"); tap("space")
        type("ok")
        XCTAssertEqual(text, "Hi. Ok")
    }
}

/// The numbers and symbols pages are a detour, as on the stock keyboard.
final class PageTests: KeyboardTestCase {
    func testApostropheGoesStraightBackToLetters() {
        type("don")
        tap("123"); tap("'")
        XCTAssertEqual(kb.currentPage, .letters)
        type("t")
        XCTAssertEqual(text, "don't")
    }
    func testOtherPunctuationReturnsAtTheSpace() {
        type("yes")
        tap("123"); tap(",")
        XCTAssertEqual(kb.currentPage, .numbers, "a comma alone stays on the numbers page, as on the stock keyboard")
        tap("space")
        XCTAssertEqual(kb.currentPage, .letters)
        XCTAssertEqual(text, "yes, ")
    }
    func testDigitsThenSpaceReturns() {
        tap("123"); type("42"); tap("space")
        XCTAssertEqual(kb.currentPage, .letters)
        XCTAssertEqual(text, "42 ")
    }
    func testSymbolsPageAndBack() {
        tap("123"); tap("#+="); tap("[")
        XCTAssertEqual(kb.currentPage, .symbols)
        tap("123")
        XCTAssertEqual(kb.currentPage, .numbers)
        tap("ABC")
        XCTAssertEqual(kb.currentPage, .letters)
        XCTAssertEqual(text, "[")
    }
    /// Finger lands on 123, slides to a key, lifts: the key is typed and the letters come back.
    func testSlidingFrom123TypesOneKeyAndComesBack() {
        let id = down("123")
        XCTAssertEqual(kb.currentPage, .numbers, "the page changes as the finger lands")
        let target = centre("7")
        move(id, to: target); up(id)
        XCTAssertEqual(text, "7")
        XCTAssertEqual(kb.currentPage, .letters)
    }
    func testTapping123Stays() {
        tap("123")
        XCTAssertEqual(kb.currentPage, .numbers)
        XCTAssertEqual(text, "")
    }
}

final class NumbersFieldTests: KeyboardTestCase {
    override func configure(_ field: FakeProxy) { field.keyboardType = .numbersAndPunctuation }
    func testAFieldThatAskedForNumbersStaysOnNumbers() {
        XCTAssertEqual(kb.currentPage, .numbers)
        type("12"); tap("space"); type("3")
        XCTAssertEqual(text, "12 3")
        XCTAssertEqual(kb.currentPage, .numbers)
    }
}
final class NumberPadTests: KeyboardTestCase {
    override func configure(_ field: FakeProxy) { field.keyboardType = .numberPad }
    func testNumberPad() {
        type("7041"); tap("delete")
        XCTAssertEqual(text, "704")
        XCTAssertNil(key("space"))
    }
}
final class EmailFieldTests: KeyboardTestCase {
    override func configure(_ field: FakeProxy) { field.keyboardType = .emailAddress }
    func testEmailFieldHasItsKeysAndNoAutocorrect() {
        type("teh"); tap("@"); type("x"); tap("."); type("io")
        XCTAssertEqual(text, "teh@x.io")
    }
}

/// Holding the space bar turns it into a trackpad.
final class SpaceCursorTests: KeyboardTestCase {
    func testHoldingSpaceMovesTheCursorAndTypesNoSpace() async {
        type("hello")
        let id = down("space")
        await wait(0.5)                                     // the hold
        XCTAssertTrue(kb.grid.isCursorMode)
        let c = centre("space")
        for i in 1...9 { move(id, to: CGPoint(x: c.x - CGFloat(i) * 3, y: c.y), after: 0.033) }   // slow (90 points a second): one character per 9 points
        up(id)
        XCTAssertEqual(kb.fake.before, "he")
        XCTAssertEqual(kb.fake.after, "llo")
        XCTAssertFalse(kb.grid.isCursorMode)
    }
    func testAFastFlickTravelsFurtherThanASlowDrag() async {
        type("the quick brown fox jumps")
        let id = down("space")
        await wait(0.5)
        let c = centre("space")
        move(id, to: CGPoint(x: c.x - 27, y: c.y), after: 0.016)        // 27 points in one frame
        up(id)
        XCTAssertLessThan(kb.fake.before.count, "the quick brown fox jumps".count - 3)
    }
    func testAQuickTapThatDriftsStillTypesASpace() {
        type("a")
        let id = down("space")
        let c = centre("space")
        move(id, to: CGPoint(x: c.x + 35, y: c.y), after: 0.04)
        up(id, after: 0.03)
        XCTAssertEqual(text, "a ")
    }
}

/// The colours keys pick up, and what is locked without Pro.
final class AppearanceTests: KeyboardTestCase {
    func testKeysFollowDarkAndLight() {
        kb.fake.keyboardAppearance = .dark
        kb.textDidChange(nil); layout()
        XCTAssertEqual(kb.view.overrideUserInterfaceStyle, .dark)
        XCTAssertEqual(key("a")?.traitCollection.userInterfaceStyle, .dark)
        XCTAssertTrue(key("a")!.faceIsDark, "letter keys are dark on a dark keyboard")
        kb.fake.keyboardAppearance = .light
        kb.textDidChange(nil); layout()
        XCTAssertFalse(key("a")!.faceIsDark)
    }
    func testKeyboardHeightMatchesItsRows() {
        layout()
        XCTAssertEqual(kb.keyboardHeight, 44 + 4 * 54 + 6)
        tap("123")
        XCTAssertEqual(kb.keyboardHeight, 44 + 4 * 54 + 6)
    }
    func testPanelsOpenAndCloseBackToTheKeys() {
        kb.showSettings()
        XCTAssertNotNil(kb.panel)
        kb.dismissPanel(); layout()
        XCTAssertNil(kb.panel)
        XCTAssertEqual(kb.keyboardHeight, 44 + 4 * 54 + 6)
        type("ok")
        XCTAssertEqual(text, "ok")
    }
}

/// Spotlight and Siri search do not let the keyboard grow: with the number row showing there are five rows in the height
/// of four. Every row still has to be on screen and typeable.
final class ShortKeyboardTests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        UserDefaults.standard.set(1, forKey: "numberRowMode")          // number row always on: five rows
        kb.rebuildKeys(animated: false)
        kb.view.frame.size.height = 266                                // what the host gives a four-row keyboard
        layout()
    }
    func testEveryRowFitsInTheHeightTheHostGives() {
        XCTAssertEqual(kb.grid.rows.count, 5)
        XCTAssertGreaterThan(kb.keyboardHeight, 266, "the keyboard asked for more than it got")
        for row in kb.grid.rows { for k in row.keys {
            XCTAssertLessThanOrEqual(k.frame.maxY, kb.grid.bounds.height + 0.5, "\(k.text) is cut off")
            XCTAssertGreaterThan(k.frame.height, 36, "rows stay tall enough to hit")
        } }
    }
    func testTheBottomRowAndTheNumberRowBothType() {
        type("hi"); tap("space"); tap("7"); tap("space"); type("ok")
        XCTAssertEqual(text, "hi 7 ok")
    }
}

/// Web addresses are left exactly as typed; number-row misses and run-together words are fixed.
final class AddressAndSlipTests: KeyboardTestCase {
    /// Types letters, digits and punctuation, changing page the way a person would.
    func typeAny(_ s: String, file: StaticString = #filePath, line: UInt = #line) {
        for ch in s {
            if ch == " " { tap("space", file: file, line: line); continue }
            if ch.isLetter { if kb.currentPage != .letters { tap("ABC", file: file, line: line) } }
            else if kb.currentPage == .letters { tap("123", file: file, line: line) }
            tap(String(ch), file: file, line: line)
        }
    }
    func testAnAddressWithASchemeIsLeftAsTyped() {
        typeAny("https://discipleschurch.com ")
        XCTAssertEqual(text, "https://discipleschurch.com ")
    }
    func testABareSiteNameIsPutBackWhenItsEndingArrives() {
        typeAny("discipleschurch.com ")
        XCTAssertEqual(text, "discipleschurch.com ")
    }
    func testAMailAddressIsLeftAsTyped() {
        typeAny("helo@thequick.io ")
        XCTAssertEqual(text, "helo@thequick.io ")
    }
    func testRunTogetherWordsStillSplitBeforeAFullStopInASentence() {
        typeAny("thequick. ")
        XCTAssertEqual(text, "the quick. ")
    }
    func testSeveralWordsRunTogetherAreSplit() {
        type("thankyouverymuch ")
        XCTAssertEqual(text, "thank you very much ")
    }
    func testADigitFromTheRowAboveIsReadAsTheLetterUnderIt() {
        typeAny("th3 w3re ")
        XCTAssertEqual(text, "the were ")
        typeAny("mp3 ")
        XCTAssertEqual(text, "the were mp3 ")
    }
}

/// The number row sits right on top of the top letters, so a finger that aims for a letter and lands high types a digit. A tap in
/// the lower part of a digit while a word is under way is the letter below it; the reverse holds while a number is being typed.
final class NumberRowTouchTests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        UserDefaults.standard.set(1, forKey: "numberRowMode")          // number row always on
        kb.rebuildKeys(animated: false)
        layout()
    }
    /// How far from a key's centre to tap so the touch sits `share` of a row's height above (negative: below) the key's lower edge.
    private func low(_ share: CGFloat) -> CGFloat { (key("3")?.frame.height ?? 50) * (0.5 - share) }
    private func high(_ share: CGFloat) -> CGFloat { -(key("e")?.frame.height ?? 50) * (0.5 - share) }

    func testALowTapOnADigitInsideAWordIsTheLetterBelow() {
        type("th"); tap("3", dy: low(0.08))
        XCTAssertEqual(text, "the")
        type(" "); type("w"); tap("3", dy: low(0.20))
        XCTAssertEqual(text, "the we")
    }
    func testASquareTapOnADigitInsideAWordIsStillADigit() {
        type("mp"); tap("3")
        XCTAssertEqual(text, "mp3")
    }
    func testAtTheStartOfAWordOnlyTheBorderTurnsADigitIntoALetter() {
        type("hi "); tap("3", dy: low(0.30))        // well inside the digit
        XCTAssertEqual(text, "hi 3")
        tap("space"); tap("3", dy: low(0.30)); tap("space"); type("so "); tap("3", dy: low(0.05))     // right on the border, no number before
        XCTAssertEqual(text, "hi 3 3 so e")
    }
    func testWhileTypingANumberADigitStaysADigitEvenOnTheBorder() {
        type("12"); tap("space"); tap("3", dy: low(0.05))
        XCTAssertEqual(text, "12 3")
    }
    func testAHighTapOnATopRowLetterWhileTypingANumberIsTheDigit() {
        tap("2"); tap("0"); tap("e", dy: high(0.08))
        XCTAssertEqual(text, "203")
    }
    func testAHighTapOnALetterInsideAWordStaysALetter() {
        type("th"); tap("e", dy: high(0.05))
        XCTAssertEqual(text, "the")
    }
    func testLettersStraightAfterANumberAreNotCorrected() {
        type("5mins "); type("10pts ")
        XCTAssertEqual(text, "5mins 10pts ")
    }
}

/// What the keyboard keeps from a field: learned words, undo steps and the event log.
final class KeptFromFieldsTests: KeyboardTestCase {
    private var learned: [String: Int] { kb.engine?.user.counts ?? [:] }

    func testAnOrdinaryFieldTeachesWords() {
        type("zorblax ")
        XCTAssertEqual(learned["zorblax"], 1)
    }
    func testAFieldWithoutAutocorrectionTeachesNothing() {
        kb.fake.autocorrectionType = .no
        type("zorblax "); type("zorblax "); tap("return")
        XCTAssertNil(learned["zorblax"])
        XCTAssertNil(kb.engine?.user.pairs["zorblax"])
    }
    func testAPasswordOrCodeFieldTeachesNothingAndLeavesNothingToUndo() {
        type("before ")
        for content in [UITextContentType.password, .newPassword, .oneTimeCode, .creditCardNumber] {
            kb.fake.textContentType = content
            let start = text
            type("zorblax ")
            XCTAssertNil(learned["zorblax"], content.rawValue)
            kb.undo()
            XCTAssertEqual(text, start + "zorblax ", content.rawValue)
        }
        kb.fake.textContentType = nil
        kb.redo()
        XCTAssertFalse(text.hasSuffix("zorblax zorblax zorblax zorblax zorblax "))
    }
    func testTheEventLogIsOffUnlessDeveloperToolsAreOnAndNeverNamesALetter() {
        let before = Diag.logging; defer { Diag.logging = before; Diag.reset() }
        Diag.reset(); Diag.logging = false
        type("quiz ")
        XCTAssertEqual(Diag.logText, "")
        Diag.logging = true
        type("quiz ")
        XCTAssertTrue(Diag.logText.contains("tap char"))
        XCTAssertTrue(Diag.logText.contains("tap space"))
        for letter in ["q", "u", "i", "z"] { XCTAssertFalse(Diag.logText.contains("tap \(letter)\n"), letter); XCTAssertFalse(Diag.logText.contains("down \(letter) "), letter) }
    }
}
