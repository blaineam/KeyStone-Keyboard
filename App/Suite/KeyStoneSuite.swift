// SPDX-License-Identifier: AGPL-3.0-or-later
import CryptoKit
import Foundation
import KeyStoneCore
import MillerSuite
import Observation
import os
import StoreKit

// The Miller Suite layer. Everything in App/Suite is built only by project.suite.yml, which links the MillerSuite package. The
// open-source build is the plain one-purchase app and carries no private registry, certificate, Suite product ids or iCloud.
//
// Pro is on when KeyStone's own purchase OR a Suite/Ultimate subscription covers it. Neither ever revokes the other: this layer
// only ever reports the Suite half to ProStore.applySuite, and the own purchase is tracked separately by ProStore.
// The keyboard extension does not link MillerSuite or touch the Suite keychain group; the app copies the verified answer into the
// shared group the keyboard already reads (SharedFlags, key ProCatalog.suiteKey).
//
// Where the Suite is shared (two keychain groups and the owner's iCloud container) is MillerSuite's own choice, made from
// MillerSuiteIdentifier in KeyStoneSuite-Info.plist. CKContainer traps, and nothing can catch it, in an app signed without the iCloud
// entitlement (KeyStone 1.0.3 build 74). MillerSuite only opens it where that plist also says MillerSuiteCloudKit, and
// Tools/check-suite-entitlements.sh stops a build whose plist and entitlements disagree. Simulators never use iCloud.

enum KeyStoneSuiteConfig {
    static let bundleID = ProCatalog.bundleID
    /// Copied in by Tools/gen-suite-project.sh.
    static let registry = "MillerSuiteRegistry"
    static let rootCertificate = "AppleRootCA-G3"
}

/// KeyStone's own one-time purchase, as the Suite's "own entitlement".
struct KeyStoneOwnEntitlement: SuiteAppEntitlement {
    var appID: String { KeyStoneSuiteConfig.bundleID }
    var ownProductIDs: [String] { [ProCatalog.productID] }

    func hasOwnEntitlement() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let tx) = result, tx.productID == ProCatalog.productID, tx.revocationDate == nil else { continue }
            return true
        }
        return false
    }
}

private struct DenyAllTrust: SuiteTrust {
    func leafKey(chain: [Data], at date: Date) throws -> P256.Signing.PublicKey { throw SuiteError.untrustedChain }
}

@MainActor @Observable
final class KeyStoneSuite {
    static let shared = KeyStoneSuite()
    /// The plan that covers KeyStone right now, bought here or in another app. nil when none does.
    private(set) var tier: SuiteTier?
    @ObservationIgnored private let access: SuiteAccess
    @ObservationIgnored private var updates: Task<Void, Never>?

    private init() {
        let trust: SuiteTrust
        if let url = Bundle.main.url(forResource: KeyStoneSuiteConfig.rootCertificate, withExtension: "cer"), let der = try? Data(contentsOf: url) {
            trust = AppleChainTrust(rootCertificateDER: der)
        } else { trust = DenyAllTrust() }
        let catalog: SuiteCatalog
        if let url = Bundle.main.url(forResource: KeyStoneSuiteConfig.registry, withExtension: "json"),
           let data = try? Data(contentsOf: url), let loaded = try? SuiteCatalog(registryJSON: data) {
            catalog = loaded
        } else { catalog = SuiteCatalog() }   // registry absent: the Suite covers nothing; own purchase is unaffected
        #if DEBUG
        // Tests and capture runs never touch the shared keychain items or iCloud.
        if ProcessInfo.processInfo.arguments.contains("-ksProTest") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            access = SuiteAccess(verifier: .forThisBuild(trust: trust, allowedBundleIDs: catalog.sellingBundleIDs.union([KeyStoneSuiteConfig.bundleID])),
                                 stores: [], own: StoreKitSuiteSource(bundleID: KeyStoneSuiteConfig.bundleID), catalog: catalog)
            return
        }
        for problem in SuiteSharing.configurationProblems() {
            Logger(subsystem: KeyStoneSuiteConfig.bundleID, category: "suite").warning("\(problem, privacy: .public)")
        }
        #endif
        access = .standard(bundleID: KeyStoneSuiteConfig.bundleID, catalog: catalog, trust: trust)
    }

    /// Call at launch and whenever the app returns to the foreground.
    func start() {
        if updates == nil {
            updates = Task { [weak self] in
                for await update in Transaction.updates {
                    if case .verified(let tx) = update { await tx.finish() }
                    await self?.refresh()
                }
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ksSuiteTest") { return }   // the keyboard probe sets the answer itself
        #endif
        _ = await access.refresh()
        let covered = await access.covers(bundleID: KeyStoneSuiteConfig.bundleID)
        let ultimate = await access.current?.tier == .ultimate
        tier = covered ? (ultimate ? .ultimate : .suite) : nil
        // Only the Suite half. The own purchase is ProStore's own business and is never lowered from here.
        let current = await access.current
        ProStore.shared.applySuite(covered: covered, plan: current.map { Self.plan($0) } ?? SuitePlan())
    }

    /// The end is passed on only when Apple's signed renewal answer says that the plan stops there; without that answer it stays open.
    private static func plan(_ e: SuiteEntitlement) -> SuitePlan {
        SuitePlan(product: e.sourceBundleID == KeyStoneSuiteConfig.bundleID ? e.productID : nil,
                  until: e.isLifetime || e.willAutoRenew || e.renewalJWS == nil ? nil : e.accessEndsAt)
    }
}
