<p align="center"><img src="docs/icon.png" width="128" alt="Stationify app icon"></p>

<h1 align="center">Stationify</h1>

<p align="center"><a href="https://github.com/ctmhod/Stationify/releases/latest">Download the latest APK</a></p>

Stationify is a simple internet radio app for Android. Type what you want to hear, pick a station, and listen.

## Screenshots

| Home | Search | Playing |
| --- | --- | --- |
| <img src="docs/screenshots/01-home.png" width="240" alt="Stationify home"> | <img src="docs/screenshots/02-search.png" width="240" alt="Searching the Radio Browser directory"> | <img src="docs/screenshots/03-playing.png" width="240" alt="Playing a station"> |
| **Your stations** | **Settings** | |
| <img src="docs/screenshots/04-saved-stations.png" width="240" alt="Saved stations"> | <img src="docs/screenshots/05-settings.png" width="240" alt="Settings"> | |

## Features

- **Search-first**: one search box on the main screen. Type a name, genre or country and Stationify searches thousands of stations from the free [Radio Browser](https://www.radio-browser.info/) directory.
- **Tap to play**: tap a search result and it starts playing. Stations you play are kept in your own list for quick access.
- **Your stations**: star favorites, reorder, rename, and change station images.
- **Background playback**: keeps playing with the screen off, with media notification and headset controls.
- **Keep the station playing**: checks the stream regularly, reconnects if it stalls, and holds a Wi-Fi lock while playing. On by default, can be switched off in Settings.
- **Black and white design**: rounded cards, a pill search bar and a black launch screen with the app icon. Follows the system light or dark theme by default.
- **Updates inside the app**: check for a new version and install it from Settings.
- **Sleep timer**: stop playback automatically after a set time.
- **Android Auto** support.

## Download

Get the latest signed APK from the [Releases](https://github.com/ctmhod/Stationify/releases) page, or straight from [Stationify.apk](https://github.com/ctmhod/Stationify/releases/latest/download/Stationify.apk). Each release has a single file, always named `Stationify.apk`, that works on every device. There are no per-processor or universal variants.

## Contact

- Issues: [github.com/ctmhod/Stationify/issues](https://github.com/ctmhod/Stationify/issues)
- Telegram: [@ctmhod](https://t.me/ctmhod)

## Build

Releases are built by GitHub Actions (`.github/workflows/release.yml`). `.github/workflows/test.yml` builds a debug APK and checks that it launches on an Android emulator, with a screenshot as evidence.

## License

Stationify is free software licensed under the [MIT License](LICENSE.md).
