## Stationify v0.1.9

### What's new
- One APK per release (Stationify-v0.1.9.apk). It runs on every phone; the per-architecture files were identical.
- Check for updates now finds the single APK.

### Tested
- Release build compiles and signs cleanly. Emulator QA (Android 12): install, launch, search, playback start, card tap, force-stop and relaunch, Arabic-locale persistence, settings, update check and download dialogs.

### Not tested
- Audible playback (CI emulator has no audio output), resume on start, the final install tap, and physical devices.

Note: v0.1.8 and older only look for an arm64-named file, so they cannot see this APK. Install v0.1.9 once by hand; updates after that work in-app.

Android 10 or later. English only.
