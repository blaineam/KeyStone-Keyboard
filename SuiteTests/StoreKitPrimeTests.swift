// SPDX-License-Identifier: AGPL-3.0-or-later
#if canImport(StoreKitTest)
import StoreKit
import StoreKitTest
import XCTest

/// Run on its own, in its own process, before the other tests (Tools/test-suite-app.sh). On a simulator that has never run a StoreKit
/// test, the first test process gets its products but `Product.purchase()` never returns; the next process buys normally. This one
/// opens the local store and buys nothing.
final class StoreKitPrimeTests: XCTestCase {
    func testLocalStoreLists() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "KeyStoneSuite", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.disableDialogs = true
        let products = try await Product.products(for: ["com.wemiller.keystone.pro"])
        XCTAssertEqual(products.count, 1)
    }
}
#endif
