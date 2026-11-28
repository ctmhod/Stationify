## Stationify v0.1.10

### What's new
- Dialogs (update available, allow installation and others) are now plain white (black in dark mode) instead of light purple on Android 12 and later.

Five signed APKs are attached (universal, arm64-v8a, armeabi-v7a, x86, x86_64). They are identical in content; pick any, arm64-v8a for most phones.

### Tested
- Release build compiles and signs cleanly. Emulator QA (Android 12): install, launch, search, playback start, card tap, force-stop and relaunch, Arabic-locale persistence, settings, update check and download dialogs.

### Not tested
- Audible playback (CI emulator has no audio output), resume on start, the final install tap, and physical devices.

Android 10 or later. English only.
