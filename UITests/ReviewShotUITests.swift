// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

/// App Review pictures: one for each purchase, with that purchase selected on the real plans screen. Tools/test-suite-app.sh shots.
final class ReviewShotUITests: PaywallTestCase {
    func testReviewScreenshotOfEveryPurchase() throws {
        for id in [Self.pro] + Self.suite + Self.ultimate {
            try launch(focus: id)
            XCTAssertTrue(offer(id).waitForExistence(timeout: 30), "\(id) must be on the plans screen")
            XCTAssertTrue(offer(id).isSelected, "\(id) must be the selected purchase")
            Thread.sleep(forTimeInterval: 3)     // the sheet and its pictures settle
            shot("review-\(id)")
            app.terminate()
        }
    }
}
