// SPDX-License-Identifier: AGPL-3.0-or-later
#if canImport(MillerSuite)
import Foundation
import SwiftUI
import StoreKit
import Security
import CryptoKit
import MillerSuite
import KeyStoneCore

// The Miller Suite layer. Built only when the MillerSuite package is linked (project.suite.yml), so the open-source build is the
// plain one-purchase app and carries no private registry, certificate or Suite product ids.
//
// Pro is on when KeyStone's own purchase OR a Suite/Ultimate subscription covers it. Neither ever revokes the other: this layer
// only ever reports the Suite half to ProStore.applySuite, and the own purchase is tracked separately by ProStore.
// The keyboard extension does not link MillerSuite or touch the Suite keychain group; the app copies the verified answer into the
// shared group the keyboard already reads (SharedFlags, key ProCatalog.suiteKey).

enum KeyStoneSuiteConfig {
    static let bundleID = ProCatalog.bundleID
    static let keychainGroup = "com.blainemiller.suite.entitlement"
    static let keychainService = "suite"
    static let cloudContainer = "iCloud.com.blainemiller.suite"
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

@MainActor
final class KeyStoneSuite {
    static let shared = KeyStoneSuite()
    private let access: SuiteAccess
    private var updates: Task<Void, Never>?

    private init() {
        let trust: SuiteTrust
        if let url = Bundle.main.url(forResource: "AppleRootCA-G3", withExtension: "cer"), let der = try? Data(contentsOf: url) {
            trust = AppleChainTrust(rootCertificateDER: der)
        } else { trust = DenyAllTrust() }
        let catalog: SuiteCatalog
        if let url = Bundle.main.url(forResource: "MillerSuiteRegistry", withExtension: "json"),
           let data = try? Data(contentsOf: url), let loaded = try? SuiteCatalog(registryJSON: data) {
            catalog = loaded
        } else { catalog = SuiteCatalog() }   // registry absent: the Suite covers nothing; own purchase is unaffected
        var envs: Set<SuiteEnvironment> = [.production]
        if Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" { envs.insert(.sandbox) }   // TestFlight and App Review
        #if DEBUG
        envs.formUnion([.sandbox, .xcode])
        #endif
        let verifier = SuiteVerifier(trust: trust, allowedBundleIDs: catalog.sellingBundleIDs.union([KeyStoneSuiteConfig.bundleID]),
                                     acceptedEnvironments: envs)
        let keychain = KeychainEntitlementStore(accessGroup: Self.keychainAccessGroup(), service: KeyStoneSuiteConfig.keychainService)
        var stores: [SuiteEntitlementStore] = [keychain]
        // CKContainer(identifier:) traps, and nothing can catch it, when the signed app lacks the iCloud entitlement or runs on a simulator.
        // KEYSTONE_SUITE_CLOUD is set in project.suite.yml next to that entitlement, and Tools/check-suite-entitlements.sh fails a build
        // that has one without the other. Without it the Suite is still shared between the apps on this iPhone, through the keychain group.
        #if KEYSTONE_SUITE_CLOUD && !targetEnvironment(simulator)
        stores.append(CloudKitEntitlementStore(containerID: KeyStoneSuiteConfig.cloudContainer))
        #endif
        access = SuiteAccess(verifier: verifier, stores: stores,
                             own: StoreKitSuiteSource(bundleID: KeyStoneSuiteConfig.bundleID), catalog: catalog)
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
        _ = await access.refresh()
        // Only the Suite half. The own purchase is ProStore's own business and is never lowered from here.
        ProStore.shared.applySuite(covered: await access.covers(bundleID: KeyStoneSuiteConfig.bundleID))
    }

    /// The shared keychain group needs the team prefix, read from the app's own default group via one probe item.
    private static func keychainAccessGroup() -> String? {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: "KeyStoneSuitePrefixProbe", kSecAttrAccount as String: "probe"]
        var query = base; query[kSecReturnAttributes as String] = true
        var out: CFTypeRef?
        var status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecItemNotFound {
            var add = base
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            add[kSecReturnAttributes as String] = true
            status = SecItemAdd(add as CFDictionary, &out)
        }
        guard status == errSecSuccess, let attrs = out as? [String: Any],
              let group = attrs[kSecAttrAccessGroup as String] as? String,
              let team = group.split(separator: ".").first, !team.isEmpty else { return nil }
        return "\(team).\(KeyStoneSuiteConfig.keychainGroup)"
    }
}

/// The paywall in a Suite build: KeyStone's own one-time Pro plus the Suite and Ultimate subscriptions. Prices come from StoreKit.
enum KeyStonePaywall {
    /// Deep teal ground, cool cyan accent: nothing in hue 32-68 (no yellow, gold or amber).
    static let theme = SuiteTheme(
        background: ["#071B24", "#0E3A4A"], surface: "#0F2C38", surfaceStroke: "#1F5568",
        accent: ["#7FE3F0", "#2FB4D6"], textPrimary: "#EEFBFE", textSecondary: "#9CC4CF", onAccent: "#04161D",
        cornerRadius: 16, surfaceStyle: .glass, motion: .full, haptics: true, titleDesign: .rounded, bodyDesign: .standard)

    static var content: SuitePaywallContent {
        func f(_ title: String, _ detail: String, _ symbol: String) -> SuitePaywallContent.Feature { .init(title: title, detail: detail, symbol: symbol) }
        return SuitePaywallContent(
            appName: "KeyStone",
            headline: String(localized: "KeyStone Pro is optional, and free with Miller Suite"),
            covers: String(localized: "Free for Miller Suite and Ultimate subscribers"),
            features: [
                f("Themes", "Eight built-in themes, design your own with live preview, and translucent keys.", "paintpalette"),
                f("Clipboard history", "Everything you copy, searchable and pinnable, on your device.", "doc.on.clipboard"),
                f("GIF search", "Find and share GIFs without leaving the keyboard.", "photo.on.rectangle"),
                f("Developer symbols", "A symbols page and tab key for code.", "curlybraces"),
            ],
            hero: AnyViewBox(Image(systemName: "keyboard").font(.system(size: 72, weight: .light)).foregroundStyle(.white)),
            termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"),
            privacyURL: URL(string: "https://wemiller.com/privacy/"))
    }
}

@MainActor
struct KeyStoneSuitePaywall: View {
    @State private var model = SuitePaywallModel(bundleID: KeyStoneSuiteConfig.bundleID, family: .utility,
                                                 lifetimeProductID: ProCatalog.productID, ownName: "KeyStone")
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SuitePaywallView(model: model, content: KeyStonePaywall.content, theme: KeyStonePaywall.theme)
            .task {
                model.onPurchased = {
                    await ProStore.shared.refresh()
                    await KeyStoneSuite.shared.refresh()
                    if ProStore.shared.isPro { dismiss() }
                }
            }
    }
}
#endif
