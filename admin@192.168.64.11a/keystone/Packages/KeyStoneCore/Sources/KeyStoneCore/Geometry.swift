// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Unit-space QWERTY geometry: x in 0...10 key widths, y in 0...3 rows (row centres at 0.5, 1.5, 2.5).
public enum KeyGeometry {
    public static let rows: [(letters: String, xOffset: Double)] = [
        ("qwertyuiop", 0.0),
        ("asdfghjkl", 0.5),
        ("zxcvbnm", 1.5),
    ]

    public static let centers: [Character: (x: Double, y: Double)] = {
        var map: [Character: (Double, Double)] = [:]
        for (r, row) in rows.enumerated() {
            for (i, ch) in row.letters.enumerated() {
                map[ch] = (row.xOffset + Double(i) + 0.5, Double(r) + 0.5)
            }
        }
        return map
    }()

    public static func distance(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }
}
