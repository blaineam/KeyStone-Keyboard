// SPDX-License-Identifier: AGPL-3.0-or-later
//
// What KeyStone's paywall shows: colors, pictures and words. KeyStonePaywall.swift says what is for sale and what is already owned.
// Every claim here is a real limit of the keyboard: PaywallClaimsTests checks the eight themes, the 30 copies and the tab key.

import KeyStoneCore
import MillerSuite
import SwiftUI

extension SuiteShowcaseStyle {
    static let keystone = SuiteShowcaseStyle(
        light: SuiteTheme(background: ["#FFFFFF", "#EFF2FF"], surface: "#EEF1FF", surfaceStroke: "#D2D6EF", accent: ["#3B4BD8", "#6A35D0"],
                                  textPrimary: "#12163F", textSecondary: "#5A6088", titleDesign: .standard),
        // Lighter than in light mode: the light accent was only 2 to 1 against the dark cards, so the chosen plan's outline and tick got lost.
        dark: SuiteTheme(background: ["#0A0D2A", "#161B52"], surface: "#1C2260", surfaceStroke: "#343C8C", accent: ["#5562F0", "#8A4FE8"],
                                  textPrimary: "#FFFFFF", textSecondary: "#C2C8F2", titleDesign: .standard))
}

extension SuiteShowcaseContent {
    @MainActor static func keystone() -> SuiteShowcaseContent {
        func picture(_ name: String, from: CGFloat = 520) -> AnyViewBox { AnyViewBox(PaywallPicture(narrow: "Paywall-\(name)", wide: "Paywall-\(name)-wide", from: from)) }
        return SuiteShowcaseContent(
            appName: "KeyStone",
            headline: String(localized: "A keyboard\nthat’s yours"),
            subheadline: String(localized: "Themes, clipboard history, GIFs and a page of symbols for code."),
            hero: picture("hero"),
            sections: [
                .card(.init(title: String(localized: "Pick a theme or make one"),
                            detail: String(localized: "Eight are ready, and you can design your own."),
                            artHeight: 206, art: picture("pick-a-theme-or-make-one"))),
                .pair(.init(title: String(localized: "Your last 30 copies"), detail: String(localized: "Pin, edit and reorder them. They stay on your device."), artHeight: 168, art: picture("everything-you-copied", from: 300)),
                      .init(title: String(localized: "GIFs as you type"), detail: String(localized: "Find one without leaving the keyboard."), artHeight: 168, art: picture("gifs-as-you-type", from: 300))),
                .card(.init(title: String(localized: "Made for code too"),
                            detail: String(localized: "A page of symbols with its own tab key."),
                            artHeight: 206, art: picture("made-for-code-too"))),
            ],
            featured: [ProCatalog.productID],
            preselected: ProCatalog.productID,
            bundlesTitle: String(localized: "Or unlock every app I make"),
            bundles: [
                .init(tier: .suite, title: String(localized: "Miller Suite"), detail: String(localized: "KeyStone and every utility."),
                      art: AnyViewBox(PaywallBundles.wall(.suite, own: ProCatalog.bundleID, colors: [Color(red: 0.247, green: 0.420, blue: 1.000), Color(red: 0.059, green: 0.639, blue: 0.780)]))),
                .init(tier: .ultimate, title: String(localized: "Ultimate"), detail: String(localized: "Every app and every game."),
                      art: AnyViewBox(PaywallBundles.wall(.ultimate, own: ProCatalog.bundleID, colors: [Color(red: 0.247, green: 0.420, blue: 1.000), Color(red: 0.627, green: 0.169, blue: 0.878)]))),
            ],
            freeNote: String(localized: "Free for everyone: swipe typing, suggestions, emoji and the number row."),
            supportNote: SupportNote.text,
            termsURL: Links.terms,
            privacyURL: Links.privacy)
    }
}
