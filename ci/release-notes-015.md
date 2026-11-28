## Stationify v0.1.5

### What's new
- Fixed: your stations are now kept reliably on phones set to Arabic and other non-English locales. Station lists are stored in a locale-independent format, and a backup copy of your list is kept automatically.
- Check for updates: Settings > About now has a "Check for updates" button. It looks for a newer version online and offers to download and install it right inside the app, with a clear progress bar. If you are up to date, it tells you.
- New app icon.
- Fresher look for the default station placeholder.

### Tested
- Release build compiles and signs cleanly (arm64).
- Emulator QA (Android 12): install, launch, search, battery prompt, playback start, force-stop and relaunch (station list survives), screen rotation, invalid stream handling, settings screen.
- Persistence verified on an Arabic (ar-EG) locale emulator: station list survives force-stop and relaunch, and the backup file is written.
- Update flow: "latest version" message when up to date, and on an older build: update-found dialog, download with progress bar, and Android's install prompt.

### Not tested
- Audible playback (CI emulator has no audio output), the final install tap (the QA build has a different signature than release builds), and physical devices. Please report any issue on the Issues page.

Android 10 or later. English only.
