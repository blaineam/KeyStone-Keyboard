// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import StoreKitTest

/// App Review screenshot of the Ultimate Lifetime purchase: the real Miller Suite paywall against a StoreKit test configuration
/// (STOREKIT_CONFIG, written at run time by Tools/review-shot/run-review-shot.sh with the private prices; never committed).
/// Needs the Suite build (project.suite.yml) in a simulator: run it in the Hank guest only. Saves the PNG to REVIEW_SHOT_OUT.
@MainActor
final class ReviewShotTests: XCTestCase {
    private var storeKit: SKTestSession?

    func testUltimateLifetimeReviewScreenshot() throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        let out = try XCTUnwrap(env["REVIEW_SHOT_OUT"], "REVIEW_SHOT_OUT not set")
        let cfg = try XCTUnwrap(env["STOREKIT_CONFIG"], "STOREKIT_CONFIG not set")
        let session = try SKTestSession(contentsOf: URL(fileURLWithPath: cfg))
        session.disableDialogs = true
        session.clearTransactions()
        storeKit = session
        let app = XCUIApplication(bundleIdentifier: "com.wemiller.keystone")
        app.launchArguments = ["-ksProTest", "real", "-KeyStoneShowPaywall", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Ultimate Lifetime'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60), "the Ultimate Lifetime card must load from the StoreKit configuration")
        let screen = app.windows.firstMatch.frame
        var swipes = 0
        while !(card.isHittable && card.frame.maxY < screen.height * 0.72) && swipes < 12 { app.swipeUp(velocity: .slow); swipes += 1 }
        sleep(2)
        XCTAssertTrue(card.isHittable)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out))
        app.terminate()
    }
}
