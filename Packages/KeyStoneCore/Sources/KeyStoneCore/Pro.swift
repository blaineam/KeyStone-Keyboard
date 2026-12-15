// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import StoreKit
import Observation

/// KeyStone Pro: one optional, one-time purchase. Everything else in the keyboard is free.
public enum ProCatalog {
    public static let productID = "com.wemiller.keystone.pro"
    /// Themes that stay free. Every other theme is part of Pro.
    public static let freeThemes: Set<String> = ["system"]
    public static let cacheKey = "keystone.pro.cached"
    /// Shared between the app and the keyboard through the keychain group. The keyboard is a separate, long-lived process with
    /// its own StoreKit state and its own UserDefaults, so a purchase made in the app has to be handed over explicitly.
    public static let sharedKey = "proUnlocked"
}

@MainActor
@Observable
public final class ProStore {
    public static let shared = ProStore()

    public private(set) var isPro: Bool
    public private(set) var product: Product?
    public private(set) var busy = false
    public private(set) var message: String?
    /// Called on the main actor whenever the entitlement changes (the keyboard rebuilds its toolbar).
    public var onChange: (() -> Void)?

    private var listener: Task<Void, Never>?

    private init() { isPro = Self.cachedPro; Self.reloadTestOverride() }

    /// The stored entitlement, held in memory so the key views can ask for it on every redraw. Read once from the shared keychain
    /// (the app writes it) and falls back to this process's own cache.
    private nonisolated(unsafe) static var storedPro: Bool = loadStored()
    private nonisolated static func loadStored() -> Bool {
        SharedFlags.getData(ProCatalog.sharedKey).map { $0.first == 1 } ?? UserDefaults.standard.bool(forKey: ProCatalog.cacheKey)
    }

    /// Last known state, readable from anywhere without waiting for StoreKit.
    public nonisolated static var cachedPro: Bool {
        if canTestOverride { return testOverride ?? true }    // dev installs default to Pro unlocked; the app can switch it off to test the free tier
        return storedPro
    }

    // MARK: Developer override (builds installed straight from Xcode only; App Store and TestFlight builds never have it)

    /// True for Debug builds and for installs with no App Store or TestFlight receipt.
    public nonisolated static let canTestOverride: Bool = {
        #if DEBUG
        return true
        #else
        guard let url = Bundle.main.appStoreReceiptURL else { return true }
        return !FileManager.default.fileExists(atPath: url.path)
        #endif
    }()
    /// Debug and test tools (touch diagnostics, typing log, the Pro test switch) stay hidden until switched on by tapping the
    /// version line in the app seven times, and can never be switched on in an App Store or TestFlight build.
    public nonisolated static var devTools: Bool { canTestOverride && SharedFlags.get("devTools") }
    public nonisolated static func setDevTools(_ on: Bool) { if canTestOverride { SharedFlags.set("devTools", on) } }
    private nonisolated(unsafe) static var testOverrideValue: Bool?
    private nonisolated static let testKey = "testProOverride"
    public nonisolated static var testOverride: Bool? { testOverrideValue }
    /// Re-read the override shared between the app and the keyboard.
    public nonisolated static func reloadTestOverride() {
        guard canTestOverride else { return }
        testOverrideValue = SharedFlags.getData(testKey).map { $0.first == 1 }
    }
    public func setTestOverride(_ on: Bool) {
        guard Self.canTestOverride else { return }
        SharedFlags.setData(Self.testKey, Data([on ? 1 : 0]))
        Self.testOverrideValue = on          // holds for this process even where the shared store cannot be written
        isPro = Self.cachedPro; onChange?()
    }

    public var priceText: String { product?.displayPrice ?? "" }

    /// Call once at launch (app and keyboard). Safe to call again.
    public func start() {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let t) = update { await t.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    /// Re-reads what the app stored in the shared keychain. The keyboard calls this each time it appears, so a purchase made in
    /// the app shows up the next time the keyboard opens without waiting on this process's own StoreKit listener.
    public func syncFromShared() {
        guard let data = SharedFlags.getData(ProCatalog.sharedKey) else { return }
        Self.storedPro = data.first == 1
        let effective = Self.cachedPro
        guard effective != isPro else { return }
        isPro = effective
        onChange?()
    }

    public func refresh() async {
        var entitled = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == ProCatalog.productID, t.revocationDate == nil { entitled = true }
        }
        if entitled { apply(true) }
        else if await isRevoked() { apply(false) }
        // Otherwise StoreKit simply has not answered yet (offline, still syncing, an extension that started a moment ago):
        // that is not evidence of a refund, so whatever was unlocked stays unlocked.
        if product == nil { product = try? await Product.products(for: [ProCatalog.productID]).first }
    }

    /// True only when the App Store says the purchase was refunded or revoked.
    private func isRevoked() async -> Bool {
        if case .verified(let t)? = await Transaction.latest(for: ProCatalog.productID) { return t.revocationDate != nil }
        return false
    }

    public func buy() async {
        guard let product else { message = "The store isn't available right now. Try again in a moment."; return }
        busy = true; message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                if case .verified(let t) = result { await t.finish(); apply(true) } else { message = "The purchase couldn't be verified." }
            case .pending: message = "Waiting for approval."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { message = "The purchase didn't go through." }
    }

    public func restore() async {
        busy = true; message = nil
        defer { busy = false }
        do { try await AppStore.sync() } catch { message = "Couldn't reach the App Store." }
        await refresh()
        if !isPro, message == nil { message = "No earlier purchase found on this Apple Account." }
    }

    private func apply(_ entitled: Bool) {
        UserDefaults.standard.set(entitled, forKey: ProCatalog.cacheKey)
        Self.storedPro = entitled
        SharedFlags.setAsync(ProCatalog.sharedKey, entitled)       // the keyboard reads this
        let effective = Self.cachedPro
        guard effective != isPro else { return }
        isPro = effective
        onChange?()
    }
}
