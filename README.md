<p align="center">
  <a href="https://wemiller.com/apps/keystone/"><img src="docs/readme/icon.png" width="128" height="128" alt="KeyStone's app icon"></a>
</p>

<h1 align="center">KeyStone Keyboard</h1>

<p align="center"><b>The keyboard you know. Quietly better.</b></p>

<p align="center">
  <a href="https://apps.apple.com/app/id6846347280"><img src="docs/readme/app-store.png" height="44" alt="Get KeyStone on the App Store"></a>&nbsp;
  <a href="https://wemiller.com/apps/keystone/"><img src="docs/readme/website.png" height="44" alt="See more on the website"></a>
</p>

<p align="center">
  <img src="docs/readme/hero.webp" width="100%" alt="Four KeyStone keyboards: light with the number row, the dark blue Midnight theme, the pale blue Ocean theme, and the emoji page with its search field">
</p>

A keyboard hears it all: the love letters, the shopping lists, the message you typed and wisely never sent. It ought to be good at keeping secrets.

KeyStone feels like the keyboard your iPhone came with, plus the small things you kept wishing for. Your typing is worked out on your device and stays there.

## What's under the keys

- **Swipe to type.** Glide from letter to letter. Autocorrect and suggestions come along for the ride.
- **It lets you win.** The word you actually typed waits in the suggestion bar, in quotes. One tap keeps it.
- **Numbers on request.** Swipe up on the toolbar for a number row, and swipe down when you're done counting.
- **Second thoughts.** Undo, redo and delete a word at a time, each with a gesture.
- **Emoji you can find.** Search by name instead of scrolling past every flag on Earth.
- **A second opinion.** Apple's writing tools can proofread a paragraph, on devices that support them.

## Free, and Pro

| Free | KeyStone Pro |
|---|---|
| Swipe typing, autocorrect and suggestions | Themes, and a designer for your own |
| Emoji search and the number row | Liquid Glass keys and accent colors |
| Undo, redo and delete by word | Clipboard history and GIF search |
| Apple's writing tools | A page of symbols for people who write code |

Pro is optional. You buy it once, with no subscription, and it's also part of the Miller Suite and Ultimate plans. [Prices are here](https://wemiller.com/apps/keystone/pricing/).

## What leaves your device

Your typing doesn't. There's no account, no analytics and no KeyStone server.

**GIF search is the one feature that goes online.** It's off until you allow it. Then your search words and your IP address go straight from your phone to KLIPY, and nothing else you type does.

**Full Access is optional.** iOS asks for it before a keyboard may use haptics, GIF search or clipboard history. Everything else works without it, and copied text stays on your device.

[The full list](docs/YOUR-DATA.md) includes what the keyboard learns and how to make it forget.

## Get it

[Download KeyStone from the App Store](https://apps.apple.com/app/id6846347280). It's free, and you need iOS 17 or later. Then open Settings, General, Keyboard, Keyboards, Add New Keyboard, and choose KeyStone.

## Build it yourself

You need a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
git clone https://github.com/blaineam/KeyStone-Keyboard.git
cd KeyStone-Keyboard
Tools/generate-klipy.sh
xcodegen generate
open KeyStone.xcodeproj
```

The third line works without a KLIPY key. For your own iPhone, put your team and bundle identifiers in `project.yml` first. [The building guide](docs/BUILDING.md) has the details.

## Lend a finger

Bugs, ideas and pull requests are all welcome. [Open an issue](https://github.com/blaineam/KeyStone-Keyboard/issues), or read [how to contribute](CONTRIBUTING.md) first. We keep things friendly here, and the [code of conduct](CODE_OF_CONDUCT.md) says how. For a security problem, please use **Report a vulnerability** on the Security tab.

## License

KeyStone's code is free software under the [GNU AGPL, version 3 or later](LICENSE). Read it, learn from it, change it and share it, as long as you pass the same freedoms on.

The name, icon and artwork stay with KeyStone, and [TRADEMARKS.md](TRADEMARKS.md) explains what that means for a fork. Bundled word and emoji data keeps [its own licenses](docs/third-party). KeyStone is independently developed and is not affiliated with or endorsed by KLIPY. GIF search is [powered by KLIPY](https://klipy.com).

<p align="center"><sub>Made by <a href="https://wemiller.com">Blaine Miller</a>, along with <a href="https://wemiller.com/apps/">a whole family of apps</a>.</sub></p>
