# Islo

A Dynamic Island for the Mac. It grows out of the notch on a MacBook and floats at the top of any other display.

![Islo showing to-dos in English, a calendar in Portuguese and the Mac's stats in German](Docs/islo.png)

## What it does

- **Music:** what's playing in Spotify or Apple Music, with controls.
- **Timer and focus sessions**, with the time left drawn around the edge.
- **Calendar and calls:** your day, a reminder before each meeting, a quick look at your camera, and a microphone button that mutes every app.
- **To-do:** press **Option + Space** in any app, type, press Return.
- **File shelf:** drag files in to keep them handy, drag them out or AirDrop them.
- **Stocks and crypto**, with price alerts.
- **Your Mac:** battery, processor, memory and storage, in four styles.
- **Volume and brightness**, animated in the island as you change them.
- Charging and headphones.

Drag the icons in the island to put them in the order you like, or hide the ones you don't use in Settings. Islo speaks English, Brazilian Portuguese, Spanish, French, German and Italian.

## Install

Islo needs macOS 14 or later and runs on Apple silicon and Intel.

1. Download `Islo-1.5.1.dmg` from [Releases](../../releases/latest).
2. Open it and drag Islo to Applications.
3. Open Islo. macOS blocks it the first time, because the app isn't notarized by Apple. Go to **System Settings, Privacy & Security** and click **Open Anyway**.

## Privacy

There's no account and no tracking. The camera and microphone turn on only when you ask, and nothing is recorded. Islo goes online for stock and crypto prices, company logos and album art.

## Build it yourself

Open `Islo.xcodeproj` in Xcode and press Run. The project file is made from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen), so run `xcodegen generate` after adding files.

`Release/make-dmg.sh` builds the app and packs it into `dist/`.

Text lives in `Islo/Languages/Localizable.xcstrings`. In code, wrap it in `L("…")`.
