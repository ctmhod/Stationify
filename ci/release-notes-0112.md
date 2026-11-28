## Stationify v0.1.12

**Download: `Stationify-v0.1.12-all-universal.apk`** (works on every phone). The arm64-v8a, armeabi-v7a, x86 and x86_64 files are also attached; they have the same content.

### What's new
- Update check fixed: only one download runs at a time. Tapping again joins the running download instead of starting another.
- If you cancel an update, the partial file is deleted. Starting again begins cleanly with one progress screen.
- A finished download is reused instead of downloaded again; leftover partial and old copies are deleted.
- Install permission: after you allow "install unknown apps" and come back, the installer starts directly, once. No extra screens or loops, even if Android restarts the app.

### Tested
- Release build compiles and signs cleanly. Emulator QA (Android 12): cancel the download, check again, download again (one file left, no partial), install-permission screen, allow it and return to the installer, plus the usual install/launch/search/playback start/card tap/restart/Arabic-locale/settings checks.

### Not tested
- Audible playback (CI emulator has no audio output), resume on start, tapping the final system Install button, and physical devices.

Android 10 or later. English only.
