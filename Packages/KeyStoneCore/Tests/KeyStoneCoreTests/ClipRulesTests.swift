// SPDX-License-Identifier: AGPL-3.0-or-later
import Testing
import Foundation
@testable import KeyStoneCore

/// Every password and code below is made up.
@Suite struct ClipRulesTests {
    @Test(arguments: ["482913", "123 456", "123-456", "G-482913", "48291377",
                      "hubsyx-9zoqnu-Tijdev", "aB3dE6gH9jK2", "Passw0rd!", "hunter2!abc", "x9#Lm2$Qp", "  x9#Lm2$Qp\n",
                      "sk4f8a7d6c5b4a3f2e1d0c9b8a7"])
    func leavesOutPasswordsAndCodes(_ text: String) { #expect(ClipRules.looksSecret(text)) }

    @Test(arguments: ["hello", "See you at 7", "Meet me at 482913 Main St", "2026", "90210", "$1,299.99", "12/30/2026", "10:45pm", "1920x1080",
                      "+1 555 010 0199", "555-010-0199", "https://example.com/a?b=C3!d", "example.com/Path2?x=1", "me.Too2@example.com",
                      "IMG_1234.HEIC", "Report-2026.pdf", "~/Library/Logs/a1B2", "/usr/bin/python3", "#Covid19", "@Some_User9",
                      "COVID-19", "iPhone17Pro", "covid-19-update-for-december-2026", "112-1234567-1234567", "caf\u{e9}2026ABcd", "日本語12345678"])
    func keepsOrdinaryCopies(_ text: String) { #expect(!ClipRules.looksSecret(text)) }

    @Test func recentCopiesLastAWeekAndPinnedOnesStay() {
        let now = Date()
        #expect(!ClipRules.expired(date: now.addingTimeInterval(-6 * 86400), pinned: false, now: now))
        #expect(ClipRules.expired(date: now.addingTimeInterval(-8 * 86400), pinned: false, now: now))
        #expect(!ClipRules.expired(date: now.addingTimeInterval(-800 * 86400), pinned: true, now: now))
    }
}
