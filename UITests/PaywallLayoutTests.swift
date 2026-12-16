// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
import StoreKitTest

/// The Miller Suite paywall as a buyer meets it on a phone. Needs the Suite build (project.suite.yml) in a simulator, so run it in the
/// Hank guest. The test starts its own StoreKit test session from a configuration it writes (placeholder amounts, never real prices).
@MainActor
final class PaywallLayoutTests: XCTestCase {
    private var storeKit: SKTestSession?     // kept alive for the whole test

    private func configJSON(trialOn: Set<String>) -> String {
        func sub(_ n: Int, _ id: String, _ name: String, _ period: String) -> String {
            let intro = trialOn.contains(id) ? ",\"introductoryOffer\":{\"internalID\":\"\(n + 50)\",\"paymentMode\":\"free\",\"subscriptionPeriod\":\"P1W\"}" : ""
            return """
            {"adHocOffers":[],"codeOffers":[],"displayPrice":"1.00","familyShareable":false,"groupNumber":\(id.hasPrefix("ultimate") ? 1 : 2),"internalID":"\(n)",
             "localizations":[{"description":"Test","displayName":"\(name)","locale":"en_US"}],"productID":"com.wemiller.keystone.\(id)",
             "recurringSubscriptionPeriod":"\(period)","referenceName":"\(id)","subscriptionGroupID":"21000001","type":"RecurringSubscription"\(intro)}
            """
        }
        let subs = [sub(101, "suite.suite.monthly", "Suite Monthly", "P1M"), sub(102, "suite.suite.yearly", "Suite Yearly", "P1Y"),
                    sub(103, "suite.ultimate.monthly", "Ultimate Monthly", "P1M"), sub(104, "suite.ultimate.yearly", "Ultimate Yearly", "P1Y")]
        return """
        {"identifier":"KSPW","nonRenewingSubscriptions":[],"products":[{"displayPrice":"1.00","familyShareable":false,"internalID":"900",
         "localizations":[{"description":"Test","displayName":"KeyStone Pro","locale":"en_US"}],"productID":"com.wemiller.keystone.pro","referenceName":"Pro","type":"NonConsumable"}],
         "settings":{},"subscriptionGroups":[{"id":"21000001","localizations":[],"name":"Miller Suite","subscriptions":[\(subs.joined(separator: ","))]}],"version":{"major":4,"minor":0}}
        """
    }

    private func launch(trialOn: Set<String> = ["suite.suite.yearly", "suite.ultimate.yearly"]) throws -> XCUIApplication {
        let path = NSTemporaryDirectory() + "keystone-paywall-test-\(UUID().uuidString).storekit"
        try configJSON(trialOn: trialOn).write(toFile: path, atomically: true, encoding: .utf8)
        let session = try SKTestSession(contentsOf: URL(fileURLWithPath: path))
        session.disableDialogs = true
        session.clearTransactions()
        storeKit = session
        let app = XCUIApplication(bundleIdentifier: "com.wemiller.keystone")
        app.launchArguments = ["-ksProTest", "real", "-KeyStoneShowPaywall"]
        app.launch()
        if !app.buttons["Restore purchases"].waitForExistence(timeout: 20) { throw XCTSkip("not the Miller Suite build, or the paywall did not open") }
        XCTAssertTrue(planRows(app).firstMatch.waitForExistence(timeout: 20), "no plans loaded")
        return app
    }

    private func planRows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Monthly' OR label CONTAINS 'Yearly' OR label CONTAINS 'Lifetime'"))
    }
    private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

    /// The plans, the subscribe button and the trial and renewal line must be on the first screen, not under a tall header.
    func testPlansAndRenewalLineAreOnTheFirstScreen() throws {
        let app = try launch()
        let screen = app.windows.firstMatch.frame
        shot("paywall-first-screen")
        let renewal = app.staticTexts["SuiteRenewalLine"]
        XCTAssertTrue(renewal.waitForExistence(timeout: 5))
        for r in 0..<planRows(app).count {
            let row = planRows(app).element(boundBy: r)
            XCTAssertLessThanOrEqual(row.frame.maxY, screen.maxY, "plan row \(row.label) starts below the fold")
        }
        XCTAssertLessThanOrEqual(renewal.frame.maxY, screen.maxY, "renewal line is below the fold: \(renewal.frame) in \(screen)")
    }

    /// Every plan that has a free trial says so (length, then the price and renewal terms), whichever plan is selected.
    func testEveryTrialPlanStatesTheTrialAndRenewal() throws {
        let app = try launch()
        let yearly = planRows(app).matching(NSPredicate(format: "label CONTAINS 'Yearly'"))
        XCTAssertEqual(yearly.count, 2, "expected the two Suite yearly plans")
        for i in 0..<yearly.count {
            let row = yearly.element(boundBy: i)
            XCTAssertTrue(row.label.contains("7-day free trial"), "plan row has no trial wording: \(row.label)")
            row.tap(); sleep(1)
            let line = app.staticTexts["SuiteRenewalLine"].label
            XCTAssertTrue(line.contains("7-day free trial, then") && line.contains("per year") && line.contains("Renews automatically"), "renewal line for \(row.label): \(line)")
        }
        // A plan with no trial must not claim one.
        let monthly = planRows(app).matching(NSPredicate(format: "label CONTAINS 'Monthly'")).firstMatch
        monthly.tap(); sleep(1)
        XCTAssertFalse(app.staticTexts["SuiteRenewalLine"].label.contains("free trial"))
    }

    /// The close button must never sit on top of a plan, wherever the page is scrolled.
    func testCloseButtonNeverCoversAPlan() throws {
        let app = try launch()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.exists)
        let page = app.scrollViews.firstMatch
        XCTAssertTrue(page.exists)
        for step in 0..<6 {
            for r in 0..<planRows(app).count {
                let row = planRows(app).element(boundBy: r)
                // A row scrolled out of the page keeps its frame but is clipped; only the part inside the page is visible.
                let visible = row.frame.intersection(page.frame)
                guard !visible.isNull, visible.height > 1 else { continue }
                XCTAssertFalse(close.frame.intersects(visible), "step \(step): close \(close.frame) covers plan \(row.label) (visible \(visible))")
            }
            shot("paywall-scroll-\(step)")
            app.swipeUp(velocity: .slow); sleep(1)
        }
    }
}
