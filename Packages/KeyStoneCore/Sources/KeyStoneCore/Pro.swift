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
    /// Whether a Miller Suite or Ultimate subscription covers KeyStone. Written by the app (which verifies the signed receipt) into
    /// the same shared keychain group the keyboard already reads, so the keyboard never has to verify or join the Suite group itself.
    public static let suiteKey = "suiteCovers"
    public static let suiteCacheKey = "keystone.pro.suite.cached"
    /// What the app knew about that plan's end (`SuitePlan`, as JSON), so the keyboard can see it without the app being opened.
    public static let suitePlanKey = "suitePlan"
    public static let bundleID = "com.wemiller.keystone"
}

/// The two independent ways to hold Pro: KeyStone's own purchase, and a Miller Suite or Ultimate subscription that covers it.
/// Pro is on when either holds. Each is stored on its own, so one lapsing or being refunded never touches the other.
public struct ProGrants: Equatable, Sendable {
    public var own: Bool
    public var suite: Bool
    public init(own: Bool = false, suite: Bool = false) { self.own = own; self.suite = suite }
    public var isPro: Bool { own || suite }
    public func settingOwn(_ v: Bool) -> ProGrants { ProGrants(own: v, suite: suite) }
    public func settingSuite(_ v: Bool) -> ProGrants { ProGrants(own: own, suite: v) }
    /// Reads the stored flags; `nil` means "never stored" and falls back to `fallback`.
    public static func load(own: Bool?, suite: Bool?, fallbackOwn: Bool, fallbackSuite: Bool) -> ProGrants {
        ProGrants(own: own ?? fallbackOwn, suite: suite ?? fallbackSuite)
    }
}

/// The plan behind the Suite half, as far as the keyboard needs it to notice its end. Written by the app next to the yes itself.
public struct SuitePlan: Codable, Equatable, Sendable {
    /// The App Store product, when the plan was bought in KeyStone: then the keyboard can ask StoreKit about it.
    public var product: String?
    /// The day access ends, set only when Apple's signed answer says that the plan won't renew.
    public var until: Date?
    public init(product: String? = nil, until: Date? = nil) { self.product = product; self.until = until }

    /// Whether the app's stored yes still counts. A plan that renews, or one without a known end, keeps counting: a renewal can't be
    /// seen while offline, so a passed date alone proves nothing.
    public func counts(at now: Date) -> Bool { until.map { now < $0 } ?? true }

    /// What the App Store last said about the subscription. `nil` where the answer isn't final, and nothing may change.
    public static func answer(subscribed: Bool, ended: Bool, endConfirmed: Bool) -> Bool? {
        if subscribed { return true }
        return ended && endConfirmed ? false : nil
    }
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
    private nonisolated(unsafe) static var grants: ProGrants = loadStored()
    private nonisolated static func loadStored() -> ProGrants {
        ProGrants.load(own: SharedFlags.getData(ProCatalog.sharedKey).map { $0.first == 1 },
                       suite: storedSuite(),
                       fallbackOwn: UserDefaults.standard.bool(forKey: ProCatalog.cacheKey),
                       fallbackSuite: UserDefaults.standard.bool(forKey: ProCatalog.suiteCacheKey))
    }

    private nonisolated static var suitePlan: SuitePlan {
        SharedFlags.getData(ProCatalog.suitePlanKey).flatMap { try? JSONDecoder().decode(SuitePlan.self, from: $0) } ?? SuitePlan()
    }
    /// The app's stored answer about the Suite, taken back once the plan's known end has passed.
    private nonisolated static func storedSuite() -> Bool? {
        SharedFlags.getData(ProCatalog.suiteKey).map { $0.first == 1 && suitePlan.counts(at: Date()) }
    }

    /// Last known state, readable from anywhere without waiting for StoreKit.
    public nonisolated static var cachedPro: Bool {
        if canTestOverride, !realMode { return testOverride ?? true }    // dev installs default to Pro unlocked; the app can switch it off to test the free tier
        return grants.isPro
    }

    // MARK: Developer override (builds installed straight from Xcode only; App Store and TestFlight builds never have it)

    /// True for Debug builds and for builds signed for development: those carry a provisioning profile, and App Store and
    /// TestFlight builds don't. A missing receipt says nothing: the keyboard looks for one in its own container, where
    /// iOS doesn't have to put it, and Pro would be open to everyone there. Without proof of a development build this is false.
    public nonisolated static let canTestOverride: Bool = {
        #if DEBUG
        return true
        #else
        return isDevelopmentInstall(Bundle.main.bundleURL)
        #endif
    }()
    nonisolated static func isDevelopmentInstall(_ bundle: URL) -> Bool {
        FileManager.default.fileExists(atPath: bundle.appendingPathComponent("embedded.mobileprovision").path)
    }
    /// Debug and test tools (touch diagnostics, typing log, the Pro test switch) stay hidden until switched on by tapping the
    /// version line in the app seven times, and can never be switched on in an App Store or TestFlight build.
    public nonisolated static var devTools: Bool { canTestOverride && SharedFlags.get("devTools") }
    public nonisolated static func setDevTools(_ on: Bool) { if canTestOverride { SharedFlags.set("devTools", on) } }
    private nonisolated(unsafe) static var testOverrideValue: Bool?
    private nonisolated(unsafe) static var realModeValue = false
    private nonisolated static let realKey = "testProReal"
    /// Dev installs only: ignore the default-unlocked override and use the real grants (own purchase, Suite), so the Suite path can be tested.
    public nonisolated static var realMode: Bool { canTestOverride && realModeValue }
    public func setRealMode(_ on: Bool) {
        guard Self.canTestOverride else { return }
        SharedFlags.setData(Self.realKey, Data([on ? 1 : 0]))
        Self.realModeValue = on
        isPro = Self.cachedPro; onChange?()
    }
    private nonisolated static let testKey = "testProOverride"
    public nonisolated static var testOverride: Bool? { testOverrideValue }
    /// Re-read the override shared between the app and the keyboard.
    public nonisolated static func reloadTestOverride() {
        guard canTestOverride else { return }
        testOverrideValue = SharedFlags.getData(testKey).map { $0.first == 1 }
        realModeValue = SharedFlags.get(realKey)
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
        let own = SharedFlags.getData(ProCatalog.sharedKey).map { $0.first == 1 }
        let suite = Self.storedSuite()
        guard own != nil || suite != nil else { return }
        Self.grants = ProGrants(own: own ?? Self.grants.own, suite: suite ?? Self.grants.suite)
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
        if let covered = await suiteAnswer() {
            var plan = Self.suitePlan
            if covered, plan.until != nil { plan.until = nil; Self.store(plan) }       // it was going to end, and renews after all
            setSuite(covered)
        }
        if product == nil { product = try? await Product.products(for: [ProCatalog.productID]).first }
    }

    /// True only when the App Store says the purchase was refunded or revoked.
    private func isRevoked() async -> Bool {
        if case .verified(let t)? = await Transaction.latest(for: ProCatalog.productID) { return t.revocationDate != nil }
        return false
    }

    /// What StoreKit says about the Suite plan bought in KeyStone, or nil when there is none or no final answer.
    private func suiteAnswer() async -> Bool? {
        guard let product = Self.suitePlan.product, case .verified(let t)? = await Transaction.latest(for: product) else { return nil }
        if t.revocationDate != nil { return false }
        guard t.expirationDate != nil, let status = await t.subscriptionStatus, case .verified(let renewal) = status.renewalInfo else { return nil }
        return SuitePlan.answer(subscribed: status.state == .subscribed || status.state == .inGracePeriod,
                                ended: status.state == .expired || status.state == .revoked,
                                endConfirmed: renewal.expirationReason != nil || !renewal.willAutoRenew)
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
        Self.grants = Self.grants.settingOwn(entitled)
        SharedFlags.setAsync(ProCatalog.sharedKey, entitled)       // the keyboard reads this
        publish()
    }

    /// Called by the app's Miller Suite layer with whether a verified Suite or Ultimate subscription covers KeyStone. Only the Suite
    /// half changes; a purchase of Pro itself is untouched either way. The keyboard reads it from the shared keychain.
    /// `plan` goes with it, so the keyboard notices the end by itself.
    public func applySuite(covered: Bool, plan: SuitePlan = SuitePlan()) {
        if covered { Self.store(plan) }
        setSuite(covered)
    }
    private nonisolated static func store(_ plan: SuitePlan) {
        if let data = try? JSONEncoder().encode(plan) { SharedFlags.setDataAsync(ProCatalog.suitePlanKey, data) }
    }
    private func setSuite(_ covered: Bool) {
        UserDefaults.standard.set(covered, forKey: ProCatalog.suiteCacheKey)
        Self.grants = Self.grants.settingSuite(covered)
        SharedFlags.setAsync(ProCatalog.suiteKey, covered)
        publish()
    }

    /// True when Pro is on only because of the Suite (no own purchase), so the app can say so.
    public var proFromSuiteOnly: Bool { Self.grants.suite && !Self.grants.own }

    private func publish() {
        let effective = Self.cachedPro
        guard effective != isPro else { return }
        isPro = effective
        onChange?()
    }
}
