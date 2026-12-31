# KeyStone Keyboard

A custom iPhone keyboard that feels like the stock one: swipe typing, autocorrect, suggestions, emoji with search, GIF search, clipboard history, themes and gestures. Everything runs on the device. What you type never leaves it.

Open source under the **GNU AGPL v3 or later** so anyone can check there is nothing to hide. The App Store build is built from this repository.

## What it does with your data
- Typing, autocorrect, swipe decoding, suggestions, next-word predictions and the typing score are all computed on the device from bundled data. Only counts are kept for the score.
- The keyboard learns from your typing: words it did not know, how you capitalise them, which words you use most, corrections you accepted or undid, and which word you tend to type after another. That is kept in one file on the device and never sent anywhere. Settings › Forget everything learned erases it. Nothing is learned in password, email, web address or number fields.
- The keyboard asks for Full Access for haptics, GIF search and clipboard history. GIF search sends the search words you type into the GIF field, and only those, straight from the phone to Klipy.
- No analytics, no accounts, no developer server.

## Build it
Requires Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
Tools/generate-klipy.sh      # writes the (gitignored) Klipy key file; works with no key
xcodegen generate
open KeyStone.xcodeproj
```

Set your own `DEVELOPMENT_TEAM` and bundle identifiers in `project.yml` to run on a device. Builds installed from Xcode start with Pro unlocked, with a switch in the app's Developer section to test the free tier.

### The Klipy key
GIFs come from [KLIPY](https://klipy.com). KeyStone is independently developed and is not affiliated with or endorsed by KLIPY.

GIF search needs a Klipy API key. The official build gets one at build time from the `KLIPY_APP_KEY` GitHub Actions secret (or `.secrets/klipy.env` locally); it is never in the repository. The key is obscured in the binary, which only keeps it out of plain-text source. A keyboard calls Klipy from the user's phone, so the key can always be extracted from a shipped app. Forks should use their own key from [Klipy](https://klipy.com) or build without one, in which case GIF search asks for the user's own key.

## KeyStone Pro
An optional one-time purchase that funds the project: eight more themes, a custom theme designer, translucent keys, accent colour, clipboard history, GIF search and the developer symbols page. The source for those features is here too. If you build it yourself you can unlock them yourself under the AGPL; buying Pro is how you support the app and keep it on the App Store.

The App Store build is made from `project.suite.yml`. It adds `App/Suite`: the plans screen, which also sells the Miller Suite plans that cover KeyStone, and the check for a plan bought in another of the owner's apps. It needs private files that are not in this repository. The build above has KeyStone Pro only, and never uses iCloud.

## Tests
```bash
swift test --package-path Packages/KeyStoneCore      # typing engine
Tools/test-clipboard-drag.sh                         # drags clipboard entries in the real keyboard on a simulator
Tools/test-suite-entitlements.sh                     # both project flavours: iCloud is used only where the app is signed for it
```

## Licence
Copyright (C) 2026 blaineam. AGPL-3.0-or-later, see `LICENSE`. Bundled data is under its own licences in `docs/third-party/`. The KeyStone name and icon are not licensed for use on forks.

Contributions are welcome. By sending one you agree it may also be distributed in the App Store build.
