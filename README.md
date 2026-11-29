# Notch Shelf

A small, personal macOS app that drops down from the MacBook notch. Hover over the notch (or drag a file onto it) and it opens into a panel with:

- **Shelf:** drop files on the notch to hold them for later, then drag them back out into any app or folder. Double-click to open, right-click for Show in Finder or Remove.
- **Weather:** current temperature, conditions, and today's high and low.
- **Battery:** percentage plus time left on battery, or time until full when charging.

It runs as a menu bar app (tray icon at the top right, no Dock icon). The menu has Keep Panel Open, Clear Shelf, Refresh Weather, Settings and Quit.

## Privacy: what leaves your Mac

No accounts, analytics, telemetry, crash reporting or cloud sync. The only network traffic is to [Open-Meteo](https://open-meteo.com), a free weather API that needs no key:

| Request | Sent to | What it contains | When |
| --- | --- | --- | --- |
| Forecast | `api.open-meteo.com` | Latitude and longitude rounded to 2 decimals (about 1 km), °F or °C | At launch, every 30 minutes, after waking from sleep, and when you press Refresh Weather |
| City search | `geocoding-api.open-meteo.com` | The city name you type in Settings | Only when you press Set City |

Like any web request, Open-Meteo also sees your IP address. Requests use an ephemeral session (no cookies, no cache) and send `NotchShelf` as the user agent.

If you choose "Use this Mac's location", macOS Location Services works out where you are. That is Apple's own system service and follows Apple's location privacy policy; the app only receives the result and rounds it before sending it to Open-Meteo. If you'd rather skip Location Services entirely, pick "Use a city" in Settings.

Stored on your Mac only:

- Shelf: `~/Library/Application Support/NotchShelf/shelf.json`. It holds file paths and bookmarks (references), not copies of your files. Files you delete or move to the Trash drop off the shelf; renamed or moved files are followed.
- Settings: the app's standard macOS preferences (`defaults read com.veermshah.notchshelf`).

## Build and run

Requirements: macOS 13 Ventura or later, and Xcode 15 or later (or the Xcode Command Line Tools with Swift 5.9+).

```bash
git clone https://github.com/veermshah/notch-shelf.git
cd notch-shelf
./scripts/build-app.sh
open "build/Notch Shelf.app"
```

The script builds a release binary with `swift build`, wraps it in `build/Notch Shelf.app` with an Info.plist (menu bar only, location permission text), and signs it ad hoc so it runs locally.

To keep it around, drag `build/Notch Shelf.app` into `/Applications`, then turn on Open at login in Settings.

To work on it in Xcode: `open Package.swift`, then Run. Running from Xcode skips the Info.plist, so the location prompt may not appear there; use "Use a city" or the built app for that.

## How it works

- `NotchPanel` is a borderless, non-activating `NSPanel` placed over the notch at a level above the menu bar, on every Space and over full screen apps.
- The notch size comes from `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`. On a Mac without a notch (or with the lid closed on an external display), a thin black lip at the top center stands in for it.
- The pointer position is polled about 12 times a second (no Accessibility or Input Monitoring permission needed). Hovering expands the panel, and it collapses 0.3 seconds after the pointer leaves.
- Battery data comes from IOKit power sources (`IOPSCopyPowerSourcesInfo`), refreshed on every power change and once a minute.
- Weather comes from Open-Meteo as described above.

## Known gaps

- Compiles cleanly (no warnings) with Swift 6.1 on a GitHub macOS 15 runner, but it has not been tried on a real MacBook yet, so the look, hover feel and drag and drop behaviour may need tuning.
- Dragging a file out of the shelf leaves it on the shelf; remove it with the x or Clear.
- Rebuilding changes the ad hoc signature, so macOS may ask for location permission again after a rebuild.
