// SPDX-License-Identifier: AGPL-3.0-or-later
import KeyStoneCore
import MillerSuite
import XCTest
#if canImport(UIKit)
import UIKit
#endif
#if canImport(StoreKitTest)
import StoreKitTest
#endif
@testable import KeyStone

/// What the plans screen sells and to whom, and how the Suite is shared. Runs inside the Suite build of the app, on a simulator, with
/// App/Suite/KeyStoneSuite.storekit as the App Store.
@MainActor
final class KeyStonePaywallTests: XCTestCase {
    private static let pro = "com.wemiller.keystone.pro"
    private static let suite = ["com.wemiller.keystone.suite.suite.monthly", "com.wemiller.keystone.suite.suite.yearly"]
    private static let ultimate = ["com.wemiller.keystone.suite.ultimate.monthly", "com.wemiller.keystone.suite.ultimate.yearly", "com.wemiller.keystone.suite.ultimate.lifetime"]
    private static let all = Set([pro] + suite + ultimate)

    // MARK: What is on the screen

    func testEveryPurchaseIsOnTheScreen() {
        XCTAssertEqual(Set(KeyStonePaywall.productIDs), Self.all)
        XCTAssertEqual(KeyStonePaywall.productIDs.count, Self.all.count)
        let content = SuiteShowcaseContent.keystone()
        XCTAssertEqual(content.featured, [Self.pro])
        XCTAssertEqual(content.preselected, Self.pro)
        XCTAssertEqual(content.bundles.map(\.tier), [.suite, .ultimate], "a bundle whose plans are for sale needs its card")
        // Every price on a card has to be one that is sold.
        for case .card(let card) in content.sections { XCTAssertTrue(card.prices.allSatisfy { Self.all.contains($0.productID) }) }
    }

    func testTheSupportNoteIsTheTranslatedOne() {
        let content = SuiteShowcaseContent.keystone()
        XCTAssertEqual(content.supportNote, SupportNote.text)
        XCTAssertFalse(content.supportNote.isEmpty)
    }

    func testBothAppearancesKeepTheHouseColors() {
        let style = SuiteShowcaseStyle.keystone
        for theme in [style.light, style.dark] { XCTAssertEqual(theme.forbiddenColors, []) }
    }

    // MARK: Nobody is sold what they have

    func testNothingOwnedLeavesEverythingForSale() {
        for tier in [nil, SuiteTier.suite, .ultimate] { XCTAssertFalse(KeyStonePaywall.owns(tier, pro: false, plan: nil)) }
    }
    func testProKeepsTheBundlesForSale() {
        XCTAssertTrue(KeyStonePaywall.owns(nil, pro: true, plan: nil))
        XCTAssertFalse(KeyStonePaywall.owns(.suite, pro: true, plan: nil))
        XCTAssertFalse(KeyStonePaywall.owns(.ultimate, pro: true, plan: nil))
    }
    func testMillerSuiteLeavesOnlyUltimate() {
        XCTAssertTrue(KeyStonePaywall.owns(nil, pro: false, plan: .suite), "the plan includes Pro")
        XCTAssertTrue(KeyStonePaywall.owns(.suite, pro: true, plan: .suite))
        XCTAssertFalse(KeyStonePaywall.owns(.ultimate, pro: true, plan: .suite))
    }
    func testUltimateLeavesNothing() {
        for tier in [nil, SuiteTier.suite, .ultimate] { XCTAssertTrue(KeyStonePaywall.owns(tier, pro: true, plan: .ultimate)) }
    }

    #if canImport(StoreKitTest)
    // MARK: Buying, restoring and refunds, with the real screen's store

    private func appStore() throws -> SKTestSession {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "KeyStoneSuite", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        return session
    }
    override func setUp() async throws {
        ProStore.shared.setRealMode(true)   // a build from Xcode counts as Pro otherwise
    }

    func testTheAppStoresProductsAllReachTheScreen() async throws {
        let session = try appStore(); defer { session.clearTransactions() }
        let store = KeyStonePaywall.store()
        await store.load()
        XCTAssertEqual(Set(store.offers.map(\.id)), Self.all)
        XCTAssertTrue(store.offers.allSatisfy { !$0.displayPrice.isEmpty })
        XCTAssertEqual(store.offers.first { $0.id == Self.pro }?.name, "KeyStone Pro")
        XCTAssertNil(store.offers.first { $0.id == Self.pro }?.bundle)
    }

    func testBuyingProUnlocksItAndARefundTakesItBack() async throws {
        let session = try appStore(); defer { session.clearTransactions() }
        let store = KeyStonePaywall.store()
        await store.load()
        let outcome = await store.buy(Self.pro)
        XCTAssertEqual(outcome, .bought)
        XCTAssertTrue(ProStore.shared.isPro)
        XCTAssertEqual(store.offers.first { $0.id == Self.pro }?.owned, true)
        XCTAssertEqual(store.offers.filter { $0.bundle != nil }.map(\.owned), Array(repeating: false, count: 5))

        // Someone who reinstalls: nothing remembered here, everything at the App Store.
        await store.restore()
        XCTAssertTrue(ProStore.shared.isPro)

        let bought = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == Self.pro })
        try session.refundTransaction(identifier: bought.identifier)
        for _ in 0..<50 where ProStore.shared.isPro { await ProStore.shared.refresh(); try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(ProStore.shared.isPro)
        XCTAssertEqual(store.offers.first { $0.id == Self.pro }?.owned, false)
    }

    // MARK: Sharing, as this app is really built

    func testInfoPlistNamesTheSharedPlacesAndICloud() throws {
        let identifiers = try XCTUnwrap(SuiteSharing.identifiers, "MillerSuiteIdentifier is missing")
        XCTAssertEqual(identifiers.keychainGroup, "com.blainemiller.suite")
        XCTAssertEqual(identifiers.legacyKeychainGroup, "com.blainemiller.suite.entitlement")
        XCTAssertEqual(identifiers.cloudContainer, "iCloud.com.blainemiller.suite")
        // Its partner is the iCloud entitlement: Tools/check-suite-entitlements.sh fails the build when only one is there.
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: SuiteSharing.cloudInfoKey) as? Bool, true)
        XCTAssertTrue(SuiteEnvironment.forThisBuild.contains(.production))
    }

    func testTheKeyboardStaysOutOfTheSuite() throws {
        let url = try XCTUnwrap(Bundle.main.builtInPlugInsURL?.appendingPathComponent("KeyStoneKeyboard.appex"))
        let keyboard = try XCTUnwrap(Bundle(url: url))
        XCTAssertNil(keyboard.object(forInfoDictionaryKey: SuiteSharing.identifierInfoKey))
        XCTAssertNil(keyboard.object(forInfoDictionaryKey: SuiteSharing.cloudInfoKey))
        XCTAssertNil(keyboard.url(forResource: "Assets", withExtension: "car"), "the plans' pictures must not be in the keyboard")
        XCTAssertNil(keyboard.url(forResource: "MillerSuite_MillerSuite", withExtension: "bundle"))
    }

    func testTheRegistryCoversKeyStoneAndEveryPictureIsThere() throws {
        let registry = try XCTUnwrap(PaywallBundles.registry, "no registry in the app")
        XCTAssertEqual(SuiteCatalog(registry: registry).family(of: ProCatalog.bundleID), .utility)
        for id in PaywallBundles.ids(.ultimate) { XCTAssertNotNil(UIImage(named: "SuiteIcon-\(id)"), "no icon for \(id)") }
        for name in ["hero", "pick-a-theme-or-make-one", "everything-you-copied", "gifs-as-you-type", "made-for-code-too"] {
            XCTAssertNotNil(UIImage(named: "Paywall-\(name)"), name)
            XCTAssertNotNil(UIImage(named: "Paywall-\(name)-wide"), name)
        }
    }

    func testTheScreensWordsAreInEveryLanguage() throws {
        for language in ["de", "es", "fr", "it", "ja", "ko", "pt-BR", "zh-Hans"] {
            let folder = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), language)
            let words = try XCTUnwrap(Bundle(path: folder))
            for key in ["Your last 30 copies", "Every app and every game.", "Purchases restored."] {
                XCTAssertNotEqual(words.localizedString(forKey: key, value: key, table: nil), key, "\(language): \(key)")
            }
        }
    }
    #endif
}
