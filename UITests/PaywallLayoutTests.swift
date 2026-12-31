// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import StoreKitTest

/// The plans screen as a buyer meets it on a phone. Needs the Suite build (project.suite.yml) in a simulator: Tools/test-suite-app.sh.
/// The open-source build has a plain list instead, and skips these.
@MainActor
class PaywallTestCase: XCTestCase {
    static let pro = "com.wemiller.keystone.pro"
    static let suite = ["com.wemiller.keystone.suite.suite.monthly", "com.wemiller.keystone.suite.suite.yearly"]
    static let ultimate = ["com.wemiller.keystone.suite.ultimate.monthly", "com.wemiller.keystone.suite.ultimate.yearly", "com.wemiller.keystone.suite.ultimate.lifetime"]

    var app: XCUIApplication!
    private(set) var storeKit: SKTestSession!     // kept alive for the whole test

    /// The simulator's App Store sells App/Suite/KeyStoneSuite.storekit, and nothing is bought yet.
    func launch(focus: String? = nil, _ more: [String] = []) throws {
        if storeKit == nil {
            guard let file = Bundle(for: PaywallTestCase.self).url(forResource: "KeyStoneSuite", withExtension: "storekit") else { throw XCTSkip("not the Miller Suite build") }
            let session = try SKTestSession(contentsOf: file)
            session.resetToDefaultState()
            session.disableDialogs = true
            session.clearTransactions()
            storeKit = session
        }
        app = XCUIApplication()
        app.launchArguments = ["-ksProTest", "real", "-KeyStoneShowPaywall", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            + (focus.map { ["-KeyStonePaywallFocus", $0] } ?? []) + more
        app.launch()
        XCTAssertTrue(element("SuiteShowcaseHeadline").waitForExistence(timeout: 30), "the plans screen did not open")
    }
    override func tearDown() async throws { storeKit?.clearTransactions(); storeKit = nil }

    func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func offer(_ id: String) -> XCUIElement { element("SuiteOffer.\(id)") }
    func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

    /// Down the page until the bundle's card is clear of the buy panel, then a tap on it.
    func openBundle(_ tier: String) {
        let card = element("SuiteBundle.\(tier)")
        for _ in 0..<12 where !(card.exists && card.isHittable && card.frame.midY < element("SuiteShowcaseBuy").frame.minY - 130) { app.swipeUp(velocity: .slow) }
        card.tap()
    }
}

final class PaywallLayoutTests: PaywallTestCase {
    /// Pro, its price, the button, the terms, Restore and the legal links are on the first screen (App Review 3.1.2(c)).
    func testProAndItsTermsAreOnTheFirstScreen() throws {
        try launch()
        XCTAssertTrue(offer(Self.pro).waitForExistence(timeout: 20))
        XCTAssertTrue(offer(Self.pro).isSelected, "a bundle is never chosen for the buyer")
        shot("paywall-first-screen")
        let screen = app.windows.firstMatch.frame
        for id in ["SuiteOffer.\(Self.pro)", "SuiteShowcaseBuy", "SuiteRenewalLine", "SuiteShowcaseRestore", "SuiteShowcaseTerms", "SuiteShowcasePrivacy"] {
            XCTAssertTrue(element(id).exists, id)
            XCTAssertLessThanOrEqual(element(id).frame.maxY, screen.maxY, "\(id) is below the screen")
        }
        XCTAssertTrue(element("SuiteShowcaseBuy").label.contains("$4.99"), element("SuiteShowcaseBuy").label)
        XCTAssertFalse(element("SuiteRenewalLine").label.contains("Renews"), "Pro is one payment")
    }

    /// Every plan states its price and that it renews, and its trial if it has one. A plan without a trial claims none.
    func testEveryPlanStatesItsTerms() throws {
        try launch()
        for (tier, plans) in [("suite", Self.suite), ("ultimate", Self.ultimate)] {
            openBundle(tier)
            for id in plans {
                XCTAssertTrue(offer(id).waitForExistence(timeout: 5), id)
                offer(id).tap()
                XCTAssertTrue(offer(id).isSelected, id)
                let terms = element("SuiteRenewalLine").label
                XCTAssertEqual(terms.contains("Renews automatically"), !id.hasSuffix("lifetime"), terms)
                XCTAssertEqual(terms.contains("7-day free trial, then"), id.hasSuffix("yearly"), terms)
            }
            shot("paywall-\(tier)")
            element("SuiteShowcaseBack").tap()
            XCTAssertTrue(offer(Self.pro).waitForExistence(timeout: 5))
        }
    }

    func testTheNotesAreOnThePage() throws {
        try launch()
        let note = element("SuiteSupportNote")
        for step in 0..<12 where !(note.exists && note.isHittable) { shot("paywall-page-\(step)"); app.swipeUp(velocity: .slow) }
        XCTAssertTrue(note.label.contains("completely optional") && note.label.contains("the app keeps working either way"), note.label)
        XCTAssertTrue(element("SuiteShowcaseFree").label.contains("number row"), element("SuiteShowcaseFree").label)
    }

    /// Buying Pro closes the screen and unlocks. Opened again, Pro is no longer for sale and the plans still are.
    func testBuyingProUnlocksItAndItIsNotSoldAgain() throws {
        try launch()
        XCTAssertTrue(offer(Self.pro).waitForExistence(timeout: 20))
        element("SuiteShowcaseBuy").tap()
        let open = app.buttons["Pro"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 20), "the setup page should say Pro")
        open.tap()
        XCTAssertTrue(offer(Self.suite[1]).waitForExistence(timeout: 20) || element("SuiteBundle.suite").exists)
        XCTAssertFalse(offer(Self.pro).exists, "Pro is bought")
        element("SuiteShowcaseClose").tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }
}
