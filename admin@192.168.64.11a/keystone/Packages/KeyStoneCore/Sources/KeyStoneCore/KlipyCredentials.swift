// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// rclone-style credential handling: a built-in default ships in the binary in obscured (not plain)
/// form, and the user may override it with their own key (blank = use the built-in). Obscuring is
/// NOT security: Klipy requires requests from the end-user client, so the key is extractable by design.
/// It only keeps the key out of plain-text source, strings dumps and the repo.
public enum Obscure {
    private static let pad: [UInt8] = Array("KeyStone/klipy/obscure/v1/7f3a91c2e8b4".utf8)

    public static func obscure(_ plain: String) -> String {
        let out = Array(plain.utf8).enumerated().map { $0.element ^ pad[$0.offset % pad.count] }
        return Data(out).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func reveal(_ obscured: String) -> String? {
        var b64 = obscured.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return nil }
        let out = data.enumerated().map { $0.element ^ pad[$0.offset % pad.count] }
        return String(bytes: out, encoding: .utf8)
    }
}

public enum KlipyCredentials {
    /// User override wins; blank/whitespace falls back to the built-in obscured default.
    public static func resolve(userKey: String?, builtInObscured: String?) -> String? {
        if let u = userKey?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty { return u }
        guard let o = builtInObscured, !o.isEmpty else { return nil }
        return Obscure.reveal(o)
    }
}
