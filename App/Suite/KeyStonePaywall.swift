// SPDX-License-Identifier: AGPL-3.0-or-later
import KeyStoneCore
import MillerSuite
import SwiftUI

/// What the plans screen sells: KeyStone Pro (once), Miller Suite (monthly, yearly) and Ultimate (monthly, yearly, once). The buying is
/// MillerSuite's `SuitePaywallModel`, as before; ProStore and KeyStoneSuite then read again what is owned, and tell the keyboard.
@MainActor
enum KeyStonePaywall {
    /// Every product on the screen, in the App Store's own ids.
    static let productIDs = [ProCatalog.productID] + StoreKitSuiteSource.productIDs(bundleID: KeyStoneSuiteConfig.bundleID, family: .utility)

    static func store() -> any SuiteShowcaseStore {
        let model = SuitePaywallModel(bundleID: KeyStoneSuiteConfig.bundleID, family: .utility, lifetimeProductID: ProCatalog.productID, ownName: "KeyStone")
        model.onPurchased = {
            await ProStore.shared.refresh()
            await KeyStoneSuite.shared.refresh()
        }
        return SuiteModelShowcaseStore(model: model, names: [ProCatalog.productID: String(localized: "KeyStone Pro")]) { _, tier in
            owns(tier, pro: ProStore.shared.isPro, plan: KeyStoneSuite.shared.tier)
        }
    }

    /// Nobody is sold what they have. `offered` is the bundle a product belongs to, nil for KeyStone Pro. A plan that includes Pro counts as
    /// Pro; someone with Miller Suite can still move up to Ultimate; Ultimate leaves nothing to sell.
    nonisolated static func owns(_ offered: SuiteTier?, pro: Bool, plan: SuiteTier?) -> Bool {
        switch offered {
        case nil: pro || plan == .suite || plan == .ultimate
        case .suite: plan == .suite || plan == .ultimate
        case .ultimate: plan == .ultimate
        case .playerWon: false   // not sold here: it is the games' plan
        }
    }

    #if DEBUG
    /// The purchase the screen opens on, for its App Review picture: `-KeyStonePaywallFocus <product id>`.
    static var captureFocus: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-KeyStonePaywallFocus"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    #else
    static var captureFocus: String? { nil }
    #endif
}

struct KeyStoneSuitePaywall: View {
    @State private var store = KeyStonePaywall.store()
    var body: some View {
        // Closes itself after a purchase: each of them unlocks everything KeyStone has.
        SuiteShowcaseView(store: store, content: .keystone(), style: .keystone, focus: KeyStonePaywall.captureFocus)
            .task {
                await ProStore.shared.refresh()
                await KeyStoneSuite.shared.refresh()
            }
    }
}
