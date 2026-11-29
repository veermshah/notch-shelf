# Brimstash

A personal macOS app that drops down from the MacBook notch. Hover over the notch, drag a file onto it, or press Control-Option-N and it opens into a panel with tabs:

- **Home:** weather, battery (percent and time left or time to full), and the **shelf**: drop files on the notch to hold them, drag them back out anywhere. Double-click to open; right-click for Show in Finder, Copy Path, AirDrop or Remove. An AirDrop button sends everything on the shelf.
- **Music and calendar:** what's playing in Music or Spotify with play, pause, skip and a progress bar, plus the rest of today's events from Calendar.
- **Clipboard history:** the last 25 things you copied, one click to copy again.
- **Timer:** one-click 1 to 60 minute timers that count down beside the notch and chime when done.
- **Mirror:** a quick camera preview before a call.
- **Buddy:** ask Claude about what's on your screen, by voice or by typing (see below).

While collapsed, the notch shows small live activities beside the camera: a music equalizer while something plays, the timer countdown, how many files are on the shelf, a charging flash when you plug in, low battery warnings at 20% and 10%, "Added" when a file lands on the shelf, and Buddy's listening and thinking states.

Other touches: adjustable hover delay, a haptic tap when it opens, a pin button to keep it open, shelf files that can expire after a day or a week, `open -a "Brimstash" somefile` puts a file on the shelf, and a menu bar menu with Add Files to Shelf, Ask Buddy and a 25-minute focus timer.

It runs as a menu bar app (tray icon at the top right, no Dock icon).

## Buddy (Claude)

Inspired by [Clicky](https://github.com/farzaa/clicky) (MIT), written from scratch here. It is **off by default**.

1. Open Settings (gear in the panel, or the menu bar icon), turn on Buddy and paste your Claude API key. The key is stored in the macOS Keychain (this Mac only), never in the repo or any file.
2. Hold **Control-Option-Space**, ask your question out loud, and let go. Or type in the Buddy tab.
3. Claude answers in the notch, reads the answer aloud with the built-in macOS voice, and when it helps, a blue cursor flies to the button or menu it's talking about.

Model: Claude Opus 5.5 by default, with Sonnet 5.5 and Haiku 5.5 in Settings. Requests use low effort for quick answers, and server-side fallback on Opus and Sonnet so a rare safety decline is retried on another model. Each question is billed to your Anthropic API account.

## Privacy: what leaves your Mac

No accounts, analytics, telemetry, crash reporting or cloud sync. There are exactly three kinds of network request:

| Request | Sent to | What it contains | When |
| --- | --- | --- | --- |
| Forecast | `api.open-meteo.com` | Latitude and longitude rounded to 2 decimals (about 1 km), °F or °C | At launch, every 30 minutes, after waking from sleep, and on Refresh Weather |
| City search | `geocoding-api.open-meteo.com` | The city name you type in Settings | Only when you press Set City |
| Buddy question | `api.anthropic.com` | Your API key (as the auth header), your question as text, a JPEG screenshot of the display under your pointer (Brimstash's own windows left out, at most 1568 px wide) if "Let Claude see the screen" is on, and the text of the last few questions and answers in the current chat | Only when Buddy is on and you ask something |

Every request uses an ephemeral session (no cookies, no cache). The servers also see your IP address, as with any web request.

What does not leave your Mac:

- **Your voice.** Buddy uses Apple's speech recognizer with on-device recognition required, so audio never leaves the Mac. If on-device recognition isn't available, voice is turned off rather than sent to Apple, and you can still type.
- **Spoken answers.** Read aloud with the built-in macOS voices.
- **Screenshots** are taken only at the moment you ask, sent once, and not saved. While it captures, the notch shows a red "Seeing screen" indicator (and macOS shows its own screen recording indicator).
- **Clipboard history** is off by default, kept in memory only, cleared when you quit, and skips items that password managers mark as concealed.
- **Calendar, music, camera:** read on this Mac. The camera runs only while the Mirror tab is open.
- **Location:** if you choose "Use this Mac's location", macOS Location Services works out where you are (Apple's system service, under Apple's privacy policy). The app rounds it before sending it to Open-Meteo. Choose "Use a city" to skip Location Services.

Stored on your Mac:

- Shelf: `~/Library/Application Support/Brimstash/shelf.json` (file paths and bookmarks, not copies of your files).
- Settings: macOS preferences (`defaults read com.veermshah.brimstash`).
- Claude API key: your login Keychain, item "com.veermshah.brimstash".

## Permissions macOS may ask for

Each is asked the first time you use the feature that needs it:

- Location (weather, if you use "this Mac's location")
- Automation for Music and Spotify (now playing and controls)
- Calendars (only after you turn the calendar on)
- Camera (Mirror tab)
- Microphone and Speech Recognition (Buddy voice)
- Screen Recording (Buddy seeing your screen; macOS may need the app restarted after you allow it)

No Accessibility or Input Monitoring permission is needed: the shortcuts use the system hotkey API.

## Install (download)

1. Download `Brimstash.dmg` from [brimstash.veermickey.com](https://brimstash.veermickey.com) (or `Brimstash-<version>.dmg` from the [Releases page](https://github.com/veermshah/notch-shelf/releases/latest) if you have repo access).
2. Open it and drag **Brimstash** onto **Applications**.
3. Open it from Applications. This build is not notarized by Apple yet, so the first time macOS blocks it. Go to System Settings, Privacy & Security, scroll down and click **Open Anyway**, then confirm. (Or run `xattr -dr com.apple.quarantine "/Applications/Brimstash.app"`.)
4. A welcome tour walks you through the notch, the weather, the extras and Buddy, asking for each permission only if you want that feature. You can rerun it from the menu bar icon (Welcome Tour).

The .dmg is a universal build (Apple silicon and Intel). The repo is private; the website serves a copy of the .dmg so anyone can download it.

## Making a release

In the GitHub Actions tab, run the **Release** workflow and give it a version like `0.3.1`. It builds a universal app, wraps it in a .dmg with an Applications shortcut, tags the commit and publishes a release with the .dmg attached. Pushing a `v0.3.1` tag does the same.

## Website

`site/` is a one-page Next.js site for the app, deployed on Vercel at https://brimstash.veermickey.com (project root directory `site`, deploys on every push to `main`). The name, tagline, URL and version live in `site/app/brand.ts`. The download is `site/public/Brimstash.dmg`: after a new release, replace that file with the new .dmg and bump `VERSION` in `brand.ts`.

```bash
cd site && npm install && npm run dev
```

## Build and run from source

Requirements: macOS 13 Ventura or later (Buddy's screenshots need macOS 14 Sonoma or later), and Xcode 15 or later (or the Xcode Command Line Tools with Swift 5.9+).

```bash
git clone https://github.com/veermshah/notch-shelf.git
cd notch-shelf
./scripts/build-app.sh
open "build/Brimstash.app"
```

The script builds a release binary with `swift build`, wraps it in `build/Brimstash.app` with an Info.plist (menu bar only, permission texts), and signs it ad hoc so it runs locally. To keep it, drag the app into `/Applications`, then turn on Open at login in Settings.

To work on it in Xcode: `open Package.swift`, then Run. Running from Xcode skips the Info.plist, so permission prompts (location, microphone, camera) may not appear there; use the built app for those.

## Shortcuts

| Shortcut | Does |
| --- | --- |
| Control-Option-N | Open or close the panel (stays open until you press it again) |
| Control-Option-Space (hold) | Talk to Buddy; let go to ask |

## How it works

- `NotchPanel` is a borderless, non-activating `NSPanel` over the notch, above the menu bar, on every Space and over full screen apps. The window is resized to exactly the visible shape so it never blocks clicks on menu bar icons.
- The notch size comes from `NSScreen.safeAreaInsets` and the auxiliary top areas. Macs without a notch get a thin lip at the top center.
- The pointer position is polled about 12 times a second (no permissions needed). Global shortcuts use Carbon's `RegisterEventHotKey`.
- Battery: IOKit power sources. Music: AppleScript through `osascript`, only for players that are already running. Calendar: EventKit. Clipboard: `NSPasteboard` change count. Screenshots: ScreenCaptureKit. Voice: `SFSpeechRecognizer` (on-device). Claude: the Messages API over HTTPS with streaming.

## Ideas borrowed from other notch apps

Feature ideas (not code) came from [boring.notch](https://github.com/TheBoredTeam/boring.notch), [Atoll](https://github.com/Ebullioscopic/Atoll) (GPL v3), [NotchDrop](https://github.com/Lakr233/NotchDrop) (MIT), [mew-notch](https://github.com/monuk7735/mew-notch) (GPL v3) and [Clicky](https://github.com/farzaa/clicky) (MIT). No source code was copied from any of them.

Left out on purpose: replacing the volume and brightness HUD (needs an event tap and Accessibility permission), lock screen widgets and system stats (more moving parts than they're worth here), album artwork for Spotify (would add a network request to Spotify's image servers), and auto-updates (would add a network request).

## Known gaps

- Compiles cleanly with Swift 6.1 on a GitHub macOS 15 runner, but has not been run on a real MacBook yet. Expect to tune the look, hover feel, drag and drop, and the music and Buddy flows.
- Dragging a file out of the shelf leaves it on the shelf; remove it with the x, Clear, or the expiry setting.
- Rebuilding changes the ad hoc signature, so macOS may ask again for permissions (and the Keychain may ask once before reading the API key) after a rebuild.
- If Control-Option-N or Control-Option-Space is already used by another app, the shortcut won't register.
