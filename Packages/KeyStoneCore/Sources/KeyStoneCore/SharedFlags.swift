// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Security

/// Tiny flags shared between the app and the keyboard through a shared keychain group (no App Group needed).
/// The keyboard records what only it can know, such as whether Full Access is on, and the app displays it.
public enum SharedFlags {
    private static let service = "com.wemiller.keystone.flags"

    public static func set(_ key: String, _ value: Bool) { setData(key, Data([value ? 1 : 0])) }
    public static func setAsync(_ key: String, _ value: Bool) { setDataAsync(key, Data([value ? 1 : 0])) }

    private static let queue = DispatchQueue(label: "keystone.flags", qos: .utility)
    /// Writes happen on a background queue: the keychain can take tens of milliseconds and must never block typing.
    public static func setDataAsync(_ key: String, _ data: Data) { queue.async { setData(key, data) } }

    public static func setData(_ key: String, _ data: Data) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        if SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
            var add = base; add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    public static func get(_ key: String) -> Bool { getData(key)?.first == 1 }

    public static func getData(_ key: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    public static let fullAccessKey = "fullAccess"
}
