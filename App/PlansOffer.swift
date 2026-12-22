// SPDX-License-Identifier: AGPL-3.0-or-later
import KeyStoneCore
import SwiftUI
#if canImport(MillerSuite)
import MillerSuite
#endif

/// Shows the optional plans on its own, rarely, to someone who uses the keyboard a lot and has bought nothing. The rule itself (how much use, how
/// rarely, never to a buyer, never near a review request) is MillerSuite's SuiteOffer. The app is only a setup and score page, so a day
/// of typing is what counts, and opening the app after it is the calm moment.
/// In the open-source build, which sells nothing here, every call does nothing.
@MainActor
enum PlansOffer {
    #if canImport(MillerSuite)
    static let center = makeCenter()

    private static func makeCenter() -> SuiteOfferCenter {
        let center = SuiteOfferCenter(
            policy: SuiteOfferPolicy(appID: KeyStoneSuiteConfig.bundleID, rules: .init(daysOfUse: 3, wins: 3, repeats: [.init(days: 30, wins: 3), .init(days: 90, wins: 3)])),
            productIDs: [ProCatalog.productID] + StoreKitSuiteSource.productIDs(bundleID: KeyStoneSuiteConfig.bundleID, family: .utility),
            ownership: {
                await ProStore.shared.refresh()
                await KeyStoneSuite.shared.refresh()
                return await .check(alreadyPaid: ProStore.shared.isPro)
            })
        return center
    }
    #endif

    static func finishedSomething() {
        #if canImport(MillerSuite)
        center.finishedSomething()
        #endif
    }
    static func calmMoment() {
        #if canImport(MillerSuite)
        center.calmMoment()
        #endif
    }
    static func startedSomething() {
        #if canImport(MillerSuite)
        center.startedSomething()
        #endif
    }
    /// A tap opened the plans.
    static func plansOpened() {
        #if canImport(MillerSuite)
        center.plansOpened()
        #endif
    }
}

extension View {
    /// Apply once, on the root of a window.
    @ViewBuilder func plansOffer() -> some View {
        #if canImport(MillerSuite)
        suiteOffer(PlansOffer.center) { KeyStoneSuitePaywall() }
        #else
        self
        #endif
    }
}
