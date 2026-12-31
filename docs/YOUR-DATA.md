# What KeyStone does with your data

The long answer, for people who read the small print. Good for you. The short answer is in the [readme](../README.md).

- Typing, autocorrect, swipe decoding, suggestions, next-word predictions and the typing score are all computed on the device from bundled data. Only counts are kept for the score.
- The keyboard learns from your typing: words it did not know, how you capitalise them, which words you use most, corrections you accepted or undid, and which word you tend to type after another. That is kept in one file on the device and never sent anywhere. Settings › Forget everything learned erases it. Nothing is learned in password, email, web address or number fields.
- The keyboard asks for Full Access for haptics, GIF search and clipboard history. Everything else works without it.
- GIF search is off until you allow it. Then it goes straight from the phone to Klipy: the search words you type into the GIF field, and, as with any website, your IP address. Nothing else you type is sent.
- Clipboard history keeps your last 30 copies, on this device only.
- No analytics, no accounts, no developer server.

You don't have to take anyone's word for it. The only code in the keyboard that talks to the internet is in [`Keyboard/Gif.swift`](../Keyboard/Gif.swift).

KeyStone is independently developed and is not affiliated with or endorsed by KLIPY. GIF search is [powered by KLIPY](https://klipy.com).
