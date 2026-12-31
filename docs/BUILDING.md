# Building KeyStone

Everything you need to run your own copy. The quick version is in the [readme](../README.md).

Requires Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
Tools/generate-klipy.sh      # writes the (gitignored) Klipy key file; works with no key
xcodegen generate
open KeyStone.xcodeproj
```

Set your own `DEVELOPMENT_TEAM` and bundle identifiers in `project.yml` to run on a device. Builds installed from Xcode start with Pro unlocked, with a switch in the app's Developer section to test the free tier.

## The Klipy key

GIFs come from [KLIPY](https://klipy.com). KeyStone is independently developed and is not affiliated with or endorsed by KLIPY.

GIF search needs a Klipy API key. The official build gets one at build time from the `KLIPY_APP_KEY` GitHub Actions secret (or `.secrets/klipy.env` locally); it is never in the repository. The key is obscured in the binary, which only keeps it out of plain-text source. A keyboard calls Klipy from the user's phone, so the key can always be extracted from a shipped app. Forks should use their own key from [Klipy](https://klipy.com) or build without one, in which case GIF search asks for the user's own key.

## KeyStone Pro in your own build

The source for the Pro features is here too. If you build KeyStone yourself you can unlock them yourself under the AGPL. Buying Pro is how you support the app and keep it on the App Store.

`project.suite.yml` is for the App Store build with the shared Miller Suite plans. It needs private files, and you don't need it.

## Tests

```bash
swift test --package-path Packages/KeyStoneCore      # typing engine
Tools/test-clipboard-drag.sh                         # drags clipboard entries in the real keyboard on a simulator
```
