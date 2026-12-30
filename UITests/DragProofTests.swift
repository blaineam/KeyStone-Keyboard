// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
@MainActor
final class DragProofTests: XCTestCase {
    func testControlInTheApp() {
        let app = XCUIApplication(); app.launchArguments = ["-dragControl"]; app.launch()
        let a = app.staticTexts["charlie"].firstMatch, b = app.staticTexts["alpha"].firstMatch
        XCTAssertTrue(a.waitForExistence(timeout: 20))
        a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.9, thenDragTo: b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: -14)), withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(2)
        print("PROBE control in app: \(app.staticTexts["control"].firstMatch.label)")
        app.launchArguments = []
    }
}
