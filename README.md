# Islo

A small island at the top of your Mac for music, timers, to-dos, files and more. It grows out of the notch on a MacBook and floats at the top of any other display.

Free and open source.

![Islo showing the last things copied, the weather in the Ocean theme and to-dos in the hand-drawn Ink theme](Docs/islo.png)

## What it does

- **Music:** what's playing in Spotify or Apple Music, with controls.
- **Timer and focus sessions**, with the time left drawn around the edge.
- **Calendar and calls:** your day, a reminder before each meeting, a quick look at your camera, and a microphone button that mutes every app.
- **To-do:** press **Option + Space** in any app, type, press Return.
- **File shelf:** drag files in to keep them handy, drag them out or AirDrop them.
- **Stocks and crypto**, with price alerts.
- **Clipboard:** the last things you copied, ready to paste again. Passwords are skipped.
- **Color picker** that copies HEX, RGB or HSL, and a button that **keeps your Mac awake**.
- **Weather**, with a warning before it rains.
- **Lyrics** that follow the song.
- **Messages** from WhatsApp, Slack and other apps you choose.
- **Finished files:** Islo tells you when a download or render is ready, and puts new screenshots on the shelf.
- **Your Mac:** battery, processor, memory and storage, in four styles.
- **Volume and brightness**, animated in the island as you change them.
- Charging and headphones.

Pick one of seven themes, from plain black to one drawn by hand. Drag the icons in the island to put them in the order you like, or hide the ones you don't use in Settings. Islo speaks English, Brazilian Portuguese, Spanish, French, German and Italian.

## A tour the first time

Islo shows you around when you open it for the first time. You choose your language, then try each thing for real: open the island, start a timer, write a to-do, drop a file. It takes about a minute and you can skip any part. To see it again, choose **Take the Tour** in Islo's menu.

![Three steps of the tour: choosing a language, starting a timer and dragging a file into the island](Docs/tour.png)

## Install

Islo needs macOS 14 or later and runs on Apple silicon and Intel.

1. Download the `.dmg` from [Releases](../../releases/latest).
2. Open it and drag Islo to Applications.
3. Open Islo. macOS blocks it the first time, because the app isn't notarized by Apple. Go to **System Settings, Privacy & Security** and click **Open Anyway**.

## Privacy

There's no account and no tracking. The camera and microphone turn on only when you ask, and nothing is recorded. Islo goes online for stock and crypto prices, company logos and album art, and once a day to ask GitHub if there's a new version. You can turn that check off.

These start only when you turn them on:

- **Messages from other apps.** Islo explains what it will read and asks you to agree to each point first. macOS has no official way to do this, so it uses the Accessibility permission to read the banners on your screen. It shows them for the apps you chose, for a few seconds, then forgets them. Nothing is saved or sent. The code is in [`NotificationReader.swift`](Islo/Services/NotificationReader.swift).
- **Clipboard history.** Kept in memory only, and gone when you quit Islo.
- **Weather.** [Open-Meteo](https://open-meteo.com) gets the city you type in, and its rough position. Islo never asks for your location.
- **Lyrics.** [LRCLIB](https://lrclib.net) gets the title, artist and length of the song.
- **Screenshots and finished files.** Islo looks at the names and sizes of new files in the folders you choose. It never changes them.

## Build it yourself

Open `Islo.xcodeproj` in Xcode and press Run. The project file is made from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen), so run `xcodegen generate` after adding files.

`Release/make-dmg.sh` builds the app and packs it into `dist/`.

Text lives in `Islo/Languages/Localizable.xcstrings`. In code, wrap it in `L("…")`.

Found a problem or have an idea? Open an [issue](../../issues).

## License

[MIT](LICENSE). You can use, change and share Islo, as long as you keep the copyright notice.

Islo isn't affiliated with Apple, Spotify, WhatsApp or the other apps it works with.
