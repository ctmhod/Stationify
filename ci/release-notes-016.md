## Stationify v0.1.6

### What's new
- Resume playback on start: when you close Stationify while a station is playing, opening the app again keeps playing it automatically. You can turn this off in Settings > General.

### Tested
- Release build compiles and signs cleanly (arm64).
- Emulator QA (Android 12): install, launch, search, playback start, force-stop and relaunch (station list survives), Arabic-locale persistence, update flow dialogs.

### Not tested
- Resume-on-start itself (CI has no audio, so playback cannot be confirmed), Audible playback (CI emulator has no audio output), the final install tap, and physical devices. Please report any issue on the Issues page.

Android 10 or later. English only.
