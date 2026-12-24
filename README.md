# GoldenNotch

[![A Mac screen of desert dunes under a black notch: files are dragged from the sand into the notch, carried to another dune and put down, and a line of text is pasted from the notch into a message](docs/film-preview.webp)](https://www.veermshah.com/projects/goldennotch/#film)

[Watch the film with sound](https://www.veermshah.com/projects/goldennotch/#film) (0:45).

A macOS app that drops down from the MacBook notch. Hover over the notch, drag a file onto it, or press Control-Option-N and it springs open into a panel with up to sixteen sections (reorder or hide them in Settings, Layout):

- **Home:** what's playing (album art, a progress bar you can drag, controls), the weather, and today: the next event plus battery percent and time left.
- **Free up memory:** in System, click Memory to see which apps hold the most and quit the heavy ones.
- **Buddy beside the pointer:** while you talk, a small golden marker follows the pointer and shows what Buddy hears and that it is thinking, and the Mac's volume drops so music doesn't drown you out. The answer is in the notch and read aloud, starting before it has finished arriving; it doesn't open the notch by itself unless the voice and the marker are both off.
- **Ask Buddy about GoldenNotch:** it carries this description, so it knows where each setting is.
- **Drop square:** shake a file while dragging and a square appears; drop files on it and it holds them, on every space, until you drag them out.
- **Buddy can do it for you:** turn on "Let Buddy use the mouse and keyboard" in Settings, Buddy, then ask for something ("open Notes and start a packing list"). Claude looks at the screen, opens apps, places windows, clicks and types with its own purple pointer, and checks its work. Off by default; needs Accessibility and Screen Recording.
  - **Take over any time:** use the mouse or keyboard and Buddy waits. A second after you stop, it looks again and carries on. Escape, or saying "stop", ends the job.
  - **Talk while it works:** hold the talk keys, or type in the Buddy section, to change the plan ("make the title blue instead").
  - **It asks first:** sending, posting, paying, deleting and signing out wait for Allow or Don't in the notch; you can also say yes or no. GoldenNotch checks the button and the key itself, as far as the app names its buttons.
  - **Speed:** Deliberate, Balanced or Fast in Settings, Buddy.
- **Buddy draws on your screen:** ask it to label the buttons or compare two things and it draws rings, boxes, arrows and words over the app. Clicks go through them. Escape, "clear the drawings" or Clear Drawings takes them away; after three minutes they go by themselves.
- **Hands-free (Control-Option-B):** Buddy keeps the microphone on and answers when you stop talking. What it hears becomes text on this Mac, and each sentence is sent to Claude, which ignores what isn't meant for it. The notch says "Hands-free" while it's on. It ends when you press the keys again, say "stop listening", or say nothing for three minutes.
- **Simple commands at once:** "scroll down", "next tab", "go back", "open Safari", "left half", "next song", "turn it down", "type hello" happen without Claude, so they're instant and free. Those that press keys or move windows need the mouse and keyboard switch.
- **Instructions for Buddy (Settings, Buddy):** things it should always know, like "Use Apple Mail for email".
- **Pomodoro:** in Timer, one button starts 25 minutes of focus, then 5 minute breaks and a 15 minute break after every fourth block; it moves on by itself and you can skip a stage.
- **A natural voice for free:** in Settings, Buddy, choose the Kokoro voice engine. It downloads an open voice model once (about 350 MB) and speaks on your Mac: no account, no bill, nothing sent anywhere.
- **System switches in Search:** Switch Dark or Light Mode, Hide or Show Desktop Icons, Show or Hide Hidden Files, Empty Trash and Quit All Apps (both ask first), Lock Screen, Clean Copied Link and Paste as Plain Text.
- **Clipboard extras (Settings, Tools, Clipboard):** your own tags for link cleaning, a shortcut that pastes without formatting and then puts your original copy back, and "Empty the clipboard" 30 seconds, 2 or 10 minutes after copying and when the screen locks (history is kept).
- **Text snippets (Settings, Tools, Text snippets):** type a trigger such as `;email` anywhere and it becomes the text you saved; `{{date}}`, `{{time}}` and `{{clipboard}}` are filled in. Snippets also appear in Search. Off by default; needs Accessibility.
- **Hold Command-Q to quit (Settings, Tools, Keyboard):** optional; a quick tap does nothing, a half-second hold quits. Needs Accessibility.
- **Uninstall and clean up:** in Search, "Uninstall an App or Clean Up" opens a window. Pick an app to see the files it left in your Library (support files, caches, preferences, containers, logs), matched only by the app's exact identifier or name, with sizes; tick what should go. The second tab lists cache and log folders by size. Everything you choose is moved to the Trash, never deleted outright. Apple's apps and macOS's own files are left alone.
- **Graphing calculator (Command-Shift-J):** floats over your screen with the key layout of a school graphing calculator. Home screen with a moving cursor, ans, entry recall (2nd enter), letters A to Z and θ as variables (5 sto→ alpha A), fractions (math, ►Frac). MATH menu: ►Frac, ►Dec, cube and cube root, abs, round, min, max, nDeriv, fnInt, factorial, nCr, nPr. Y= for six functions, window with Xscl and Yscl, graph with a free cursor, trace, the ZOOM menu (Zoom In, Zoom Out, ZDecimal, ZSquare, ZStandard, ZTrig, ZoomFit), CALC (2nd trace: zero, minimum, maximum, intersect, dy/dx, worked out for the visible window), and TABLE (2nd graph). MODE switches radians and degrees. Keyboard typing works; Escape or 2nd ON closes it; drag it anywhere. Change the shortcut in Settings, Tools, Keyboard. STAT, lists, matrices, programs, DISTR, TEST and complex numbers are not there yet, and those keys say so.
- **Autocomplete as you type (Settings, Tools, Autocomplete):** off by default. When you pause while typing in any app, a grey suggestion for the next few words appears beside the cursor; Tab takes it, any other key ignores it. The text just before your cursor (up to about 1,500 characters) is sent to Claude (Haiku) with your Buddy key to make the suggestion (a small cost each). Never from password fields or the apps the clipboard ignores, and nothing is logged or kept. Needs Accessibility; apps that don't tell macOS where the cursor is (some web and Electron apps) get no suggestions.
- **Every Mac:** one app for Apple silicon and Intel, macOS 13 or later, with or without a notch. The Kokoro voice needs Apple silicon, so on an Intel Mac it isn't offered and Buddy uses the Mac's own voice or ElevenLabs.
- **Calculator and the clipboard:** pressing Enter copies the answer. Double-clicking an earlier line copies it into the current one. Command-V pastes a number or a whole expression (thousands commas, currency signs, × and ÷, `sqrt(`, `pi` and `**` are understood), and Command-C copies the current line or the last answer.
- **Buddy picks the model (Settings, Buddy, Model: Automatic, the default):** Haiku for a quick look at the screen, Sonnet when the question is long or asks to explain, fix or write something, and Sonnet when Buddy works the Mac for you. Opus is used only if you choose it.
- **Usage section:** Claude and OpenAI side by side. Each shows a ring for every plan limit (how full it is and when it resets), a bar for each of the last seven days, and totals for today and the week. Claude's numbers come from Claude Code; OpenAI's come from the logs Codex keeps on this Mac, so its limits are as fresh as Codex's last run. Clicking your Claude usage beside the closed notch opens it.
- **Easy on the battery:** the music bars don't keep the processor busy, and GoldenNotch logs its own energy use once a minute.
- **Getting around:** the open panel shows one section at a time. The top bar has a grid button (every section as tiles), Search, and then an icon for each section in your order. You can also swipe sideways with two fingers anywhere on the open panel.
- **Swipe on the notch:** two fingers left or right on the closed notch for the next or previous song, down to open it, and up on the open panel to close it. On by default (Settings, Notch). If it opens before you can swipe, choose a longer hover delay there.
- **Search:** Control-Option-K opens one field that launches apps, finds files by name, runs commands (take a screenshot, start a timer, keep the Mac awake, sleep the display), jumps to any tab by name, does sums ("15% of 240") and opens web addresses. Return runs, Command-Return shows a file in Finder. What you open most rises to the top.
- **Quick tools in Search:** "Copy Text from Screen" (drag over anything, its text is copied), "Pick a Color" (copies the hex code), "Mirror Displays" and "Extend Displays" when a second display is connected, and "port 3000" to stop whatever of yours is listening on a port. Set your own screenshot shortcut in Settings, Tools, Screenshots. With a second display connected, Command-Shift-P opens an Extend / Mirror picker, like Windows + P (change the keys in Settings, Tools, Second display).
- **Music:** big album art with a glow in its color, scrubbing, lyrics, and a sound output picker. Music, Spotify and anything else macOS shows as Now Playing, like YouTube in a browser.
- **Lyrics that follow the song:** the speech bubble button in Music shows the words and keeps up line by line; click a line to jump to it. Turn on "Look up lyrics that follow the song" in Settings, Music & Controls; without it you only get the words saved in Apple Music, which rarely have times. "Show the line being sung under the closed notch" is next to it. Both are off by default.
- **Volume and brightness in the notch:** "Show them in the notch instead of the macOS pop-ups" in Settings, Music & Controls makes the volume, brightness and keyboard light keys show their level beside the camera. Hold Option and Shift for smaller steps. Off by default; needs Accessibility. "Also show volume changes in the notch" keeps the macOS pop-up and needs no permission.
- **Downloads:** "Show downloads in the notch" in Settings, Notch shows how far along a file is and says when it's done, and can put it on the shelf. It watches only your Downloads folder. Off by default.
- **Status changes:** Focus, the screen being recorded or shared, and switching keyboard language show in the notch. Caps Lock, going offline and VPN, and unlocking the Mac can be turned on too, in Settings, Notch, Status changes.
- **Window snapping:** turn on "Snap windows with Control-Option shortcuts" in Settings, Music & Controls for the shortcuts below. You can then also drag a window up to the notch and let go over one of eight layouts: halves, full, thirds or two thirds. Off by default; needs Accessibility.
- **Lock screen player (experimental):** shows the song and its buttons on the lock screen, so its name is visible while the Mac is locked. Turn it on in Settings, Music & Controls. macOS has no official way to do this, so an update may stop it working.
- **Claude usage:** beside the closed notch whenever nothing else is showing: your plan's session and weekly limits, like "42% · 18%" (the percentages Claude Code's /usage shows, shared by the Claude app, Cowork, Claude in Chrome and Claude Code), in quiet gray, amber past 75% and red past 90%, or today's Claude Code tokens from its logs in `~/.claude` when the limits can't be read. The limits are read with the sign-in Claude Code saved on your Mac, the same undocumented way /usage reads them, so they may stop showing after an update. Turn it off, or turn off just the limits, in Settings, Layout, Show in the closed notch.
- **Screenshots:** your recent screenshots from the folder macOS saves them to, whether or not they went to the clipboard. Drag one out, click to Quick Look, right-click to copy, add to the shelf or show in Finder.
- **Shelf:** drop files on the notch to hold them, drag them back out anywhere (several at once after Command-click), AirDrop them, or let them expire after a day or a week. The first tile is the whole stack: drag it to move every file at once, or right-click it for AirDrop, Share, Zip, Copy Paths and Show in Finder. Recently Removed (the clock button) keeps the last 30 files you took off, so you can put them back. Optionally, shake a file while dragging it to open the shelf. Space opens Quick Look, Command-V pastes images, text or files from the clipboard, and right-click converts images to PNG, JPEG or HEIC, resizes them, compresses PDFs or zips files. New files go in the app's data folder under "Made on Shelf", never next to your originals.
- **Calendar:** a month grid you can click through, the picked day's events, and a heads-up in the notch when an event starts.
- **Notes:** quick notes saved as plain text on your Mac, and a teleprompter that scrolls a note (or the clipboard) in a strip right under the camera. It's hidden from screen sharing and recordings in apps that respect macOS's sharing setting; a few capture tools may still record it.
- **Clipboard:** text, links, images, files and colors you copied, in a window laid out like Raycast's clipboard history: a filter field, a type picker (Command-P), the list grouped by Pinned, Today, Yesterday and so on, a preview with an Information list (source app, characters, words, image size, times copied), and an Actions menu (Command-K) with Paste, Copy, Paste as Plain Text, Pin, Open, Show in Finder, Copy Text from Image, color formats and Delete. Control-Option-V opens it from anywhere; click the shortcut in the window's bottom bar to pick another. One click pastes an item into the app you were using, in this window and in the notch's Clipboard section; Shift-click pastes plain text and Command-click only copies. Return, Shift-Return and Command-Return do the same, and Command-1 to 9 pastes that item. Pasting needs Accessibility; without it the item is copied, the notch says so, and you press Command-V yourself. Copying the same thing again moves it to the top and counts it. Text in copied images is read on this Mac with macOS's own text recognition, so you can search it. Off by default, saved on this Mac so it survives restarts and updates (or only pinned items, if you turn that off), 50 to 500 items, optionally only for a day to 3 months, and it never keeps copies from password managers or apps you add to its ignore list. API keys and tokens are kept masked, with a Show button (see Privacy below).
- **Timer:** one-click timers, a stopwatch with laps, 20-20-20 eye break reminders, and world clocks for up to four cities. The names at the top of each card switch between them.
- **Controls:** keep the Mac awake, volume and output device, a volume slider for each app that is playing sound (macOS 14.2 or later; an app you turn down is played back quieter through a system audio tap, nothing is recorded), Bluetooth quick connect for paired devices, and your Shortcuts.
- **Private text stays private:** copying or dragging a screenshot out of the Shots tab covers email addresses, phone, card and account numbers and keys with solid black. The text is found on this Mac and the original file is never changed. Right-click for Copy Original, or Choose What's Hidden to click any text on or off; Settings has "never hide" and "always hide" lists.
- **System:** processor, graphics, memory, network speed, ping and heat, each with the last two minutes as a small graph. Read only while the tab is open. Ping is the time to open a connection to 1.1.1.1; nothing is sent over it.
- **Mirror:** a quick camera check before a call.
- **Coding agents (opt-in):** your Claude Code sessions, and Allow Once or Deny for their permission requests without switching to the terminal.
- **Buddy:** ask Claude about your screen by voice or typing, or circle anything by holding Control-Option-Command (see below).

While closed, the notch shows live activities beside the camera: album art and an equalizer tinted to match while music plays, the timer or stopwatch, keep-awake, shelf count, a charging flash, low battery, the new song when it changes, Focus and keyboard language changes, screen recording, a countdown to your next video call, events starting, eye breaks, a dot while the mic or camera is on, coding agents waiting on you, Buddy listening or thinking, and your Claude usage when nothing else is showing. Volume, brightness, lyrics, downloads, Caps Lock, VPN and Bluetooth devices with their battery levels join them once you turn them on. Settings, Layout lets you turn any of these off (volume and brightness stay if they replace the macOS pop-ups). Some drop a line below the notch like a notification.

Other touches: spring animations, a hover delay you can set, a haptic tap when it opens, a pin to keep it open, battery health and cycle count, `open -a "GoldenNotch" somefile` puts a file on the shelf, and a menu bar menu with Add Files to Shelf, Ask Buddy, Circle to Search, Keep Mac Awake and a 25-minute focus timer.

It runs as a menu bar app (tray icon at the top right, no Dock icon).

## Buddy (Claude)

Inspired by [Clicky](https://github.com/farzaa/clicky) (MIT), written from scratch here. It is **off by default**.

1. Open Settings (gear in the panel, or the menu bar icon), turn on Buddy and paste your Claude API key. The key is stored in the macOS Keychain (this Mac only), never in the repo or any file.
2. Hold **Control and Option** together (nothing else; Command and Option works too), ask your question out loud, and let go. Or type in the Buddy tab.
3. Claude answers in the notch, reads the answer aloud with the built-in macOS voice, and when it helps, a blue cursor flies to the button or menu it's talking about and circles it.

**Knowing the app:** Buddy tells Claude which app and version you're using (and the window's title, unless you turn that off), so answers match your version. Turn on "Read the app's buttons and menus" (needs Accessibility) and Buddy also reads the names of the front window's controls and the app's menu bar with shortcuts, so it can name exact menu paths and point at a control's real position instead of guessing from pixels. The notch says "Reading this window" while it does.

**App guides:** Buddy keeps one small Markdown guide per app you ask about, in `~/Library/Application Support/GoldenNotch/Guides/`: the app's menus and shortcuts (when it may read them), lines from the help book the app ships inside its bundle, and answers you marked with This Worked. It goes with questions about that app (marked for prompt caching, so repeat questions cost less) and rebuilds when the app updates, keeping your saved answers. Settings, Buddy, Manage Guides lists them with Open, Rebuild and Delete. Apps on the clipboard's ignore list never get one.

**Walkthroughs:** for tasks that take several clicks, Buddy can answer with up to five steps. The arrow shows one step at a time and moves on when you click where it points, or press Next in the Buddy tab. Escape or Stop ends it.

**Circle to search:** with Buddy on, hold Control, Option and Command for a moment, then drag around anything on screen and let go. Only the area you circled is captured and sent, and Buddy explains it in the notch.

Model: Automatic by default (Haiku for quick questions, Sonnet for harder ones), or pick Opus 5.5, Sonnet 5.5 or Haiku 5.5 in Settings, Buddy. Requests use low effort for quick answers (medium when a screenshot goes along), and server-side fallback on Opus and Sonnet so a rare safety decline is retried on another model. Each question is billed to your Anthropic API account.

## Privacy: what leaves your Mac

No accounts, analytics, telemetry, crash reporting or cloud sync. There are nine kinds of network request (besides Kokoro's one-time download and System's ping, described elsewhere here), and five are off unless you turn them on: Buddy's questions, autocomplete, the ElevenLabs voice, Spotify album art and lyrics.

| Request | Sent to | What it contains | When |
| --- | --- | --- | --- |
| Forecast | `api.open-meteo.com` | Latitude and longitude rounded to 2 decimals (about 1 km), °F or °C | At launch, every 30 minutes, after waking from sleep, and on Refresh Weather |
| City search | `geocoding-api.open-meteo.com` | The city name you type in Settings | Only when you press Set City |
| Claude plan limits | `api.anthropic.com` | The sign-in token Claude Code saved on your Mac (as the auth header), and nothing else | Every 5 minutes while GoldenNotch runs, if the setting is on (it is by default) and Claude Code is signed in |
| Buddy question | `api.anthropic.com` | Your API key (as the auth header), your question as text, a JPEG screenshot of the display under your pointer (GoldenNotch's own windows left out, at most 2576 px wide) if "Let Claude see the screen" is on, or only the area you circled, the front app's name, version and bundle id and its focused window's title (each can be turned off; titles are never read from apps on the clipboard's ignore list), the names, roles and shortcuts of that window's controls and the app's menus if "Read the app's buttons and menus" is on (never field values, document text or password fields), that app's guide from this Mac (its menus, bundled help and answers you marked as working) if guides are on, your instructions for Buddy, and the text of the last few questions and answers in the current chat. While Buddy works the Mac, a new screenshot after each step | Only when Buddy is on and you ask something. With hands-free on, that is each sentence the microphone picks up |
| Autocomplete | `api.anthropic.com` | Your API key (as the auth header), the text just before your cursor (about 1,500 characters at most) and the app's name | Only if you turn on "Suggest the next words as you type", when you pause while typing |
| Buddy's ElevenLabs voice | `api.elevenlabs.io` | What Buddy says out loud, with your own ElevenLabs key | Only if you add an ElevenLabs key and pick that voice; otherwise Buddy speaks with the Mac voice on this Mac |
| Spotify album art | `i.scdn.co` (Spotify's image server) | A request for the current song's cover image | Only if you turn on "Load Spotify album art", once per song |
| Lyrics | `lrclib.net` | The song's title, artist, album and length, and GoldenNotch's version | Only if you turn on "Look up lyrics that follow the song", for songs without timed lyrics of their own |
| Update check | `goldennotch.veermickey.com/appcast.xml` | A request for the update feed with GoldenNotch's name and version in the user agent (no system profile), then the new .dmg if there is one | On launch and every 3 hours while "Check for updates automatically" is on (on by default), and when you press Check Now. Builds made without the update signing key never check |

Every request uses an ephemeral session (no cookies, no cache). The servers also see your IP address, as with any web request.

Search looks everything up on this Mac. Only "Search the web" and typed web addresses open your browser, which then makes its own request.

What does not leave your Mac:

- **The diagnostics log.** `~/Library/Logs/GoldenNotch/goldennotch.log` (about 1 MB at most, one older file kept) records what the app did: launches, hiding and showing, display changes, stalls, errors, with app bundle ids at most. Never window titles, clipboard contents, file names, questions or keys. Export Diagnostics in the menu bar menu copies it and macOS's crash reports for GoldenNotch to a folder on your Desktop; nothing is sent anywhere.

- **Your voice.** Buddy uses Apple's speech recognizer with on-device recognition required, so audio never leaves the Mac. If on-device recognition isn't available, voice is turned off rather than sent to Apple, and you can still type.
- **Spoken answers.** Read aloud on this Mac with the built-in macOS voices or with Kokoro. Kokoro's one-time download comes from GitHub (`github.com/k2-fsa/sherpa-onnx` releases) only when you press Download.
- **Screenshots** are taken only at the moment you ask, sent once, and not saved. While it captures, the notch shows a red "Seeing screen" indicator (and macOS shows its own screen recording indicator).
- **Clipboard history** is off by default. When on, it's saved to `~/Library/Application Support/GoldenNotch/clipboard-history.json`, with copied images in `clipboard-images/` next to it, both readable by your user account only, so it survives quitting, restarts and updates. Turn off "Keep history after quitting" to save only pinned items. It ignores copies made in password managers and any app you add to the ignore list, and skips items that password managers mark as concealed. Anything that looks like an API key, token or secret line (like `sk-...`, `ghp_...` or `API_KEY=...`) is kept with its text in your login Keychain (this Mac only, not iCloud), never in the history file, and shown masked; turn off Save API keys and tokens to skip them as before. Pasting one back marks it concealed so other clipboard tools don't keep it.
- **Calendar, music, camera:** read on this Mac. Apple Music album art and the lyrics saved with its songs are read from the Music app. The camera runs only while the Mirror tab is open.
- **Notes, Bluetooth, sound, brightness, downloads, status changes, Shortcuts, battery health, window snapping:** all local. Notes are a text file in the app's data folder.
- **Coding agents** (off until you turn it on and press Install): Claude Code's hooks send each session's folder, state and permission requests to GoldenNotch over a Unix socket at `~/Library/Application Support/GoldenNotch/agents.sock` that only your user can open. Nothing is allowed for you, and if you don't answer, Claude Code asks in the terminal as usual. Install backs up `~/.claude/settings.json` first; Remove takes out only GoldenNotch's lines.
- **Meeting countdown:** looks for Zoom, Meet, Teams and Webex links in calendar events already loaded on this Mac. Join just opens the link.
- **Mic and camera dot:** Core Audio and Core Media tell GoldenNotch when any app is using the mic or a camera. It doesn't know which app and never records anything.
- **AirPods and accessory batteries:** read from macOS's own Bluetooth report when a device connects and when Controls opens, then every 15 minutes only while a device with a battery is connected.
- **Location:** if you choose "Use this Mac's location", macOS Location Services works out where you are (Apple's system service, under Apple's privacy policy). The app rounds it before sending it to Open-Meteo. Choose "Use a city" to skip Location Services.

Stored on your Mac:

- Shelf: `~/Library/Application Support/GoldenNotch/shelf.json` (file paths and bookmarks, not copies of your files).
- Notes: `~/Library/Application Support/GoldenNotch/notes.txt`.
- Settings: macOS preferences (`defaults read com.veermshah.brimstash`).
- Claude API key: your login Keychain, item "com.veermshah.brimstash".

## Permissions macOS may ask for

Each is asked the first time you use the feature that needs it:

- Location (weather, if you use "this Mac's location")
- Automation for Music and Spotify (now playing and controls), System Events and Finder (dark mode and Empty Trash in Search)
- Calendars (only after you turn the calendar on), and Reminders (only if you turn on Use Apple Reminders)
- Desktop folder (your recent screenshots, if macOS saves them there)
- Downloads folder (only after you turn on "Show downloads in the notch")
- Camera (Mirror tab)
- Microphone and Speech Recognition (Buddy voice)
- Screen Recording (Buddy seeing your screen and circle to search; macOS may need the app restarted after you allow it)
- Bluetooth (only after you turn on Bluetooth quick connect)
- Accessibility, for anything that presses or catches keys or moves windows: pasting from the clipboard history, volume and brightness keys in the notch, window snapping, text snippets, Hold Command-Q, autocomplete, Lock Screen and Paste as Plain Text, and Buddy reading menus or using the mouse and keyboard

No Input Monitoring permission is needed: the shortcuts use the system hotkey API. Volume changes are read through Core Audio, which needs no permission.

## Install (download)

1. Download `GoldenNotch.dmg` from [goldennotch.veermickey.com](https://goldennotch.veermickey.com) (or `GoldenNotch-<version>.dmg` from the [Releases page](https://github.com/veermshah/notch-shelf/releases/latest) if you have repo access).
2. Open it and drag **GoldenNotch** onto **Applications**.
3. Open it from Applications. This build is not notarized by Apple yet, so the first time macOS blocks it. Go to System Settings, Privacy & Security, scroll down and click **Open Anyway**, then confirm. (Or run `xattr -dr com.apple.quarantine "/Applications/GoldenNotch.app"`.)
4. A welcome tour walks you through the notch, the weather, the extras and Buddy, asking for each permission only if you want that feature. You can rerun it from the menu bar icon (Welcome Tour).

The .dmg is a universal build (Apple silicon and Intel). The repo is private; the website serves a copy of the .dmg so anyone can download it.

## Making a release

In the GitHub Actions tab, run the **Release** workflow and give it a version like `0.3.1`. It builds a universal app, wraps it in a .dmg with an Applications shortcut, tags the commit and publishes a release with the .dmg attached. Pushing a `v0.3.1` tag does the same.

The same run then updates the website by itself: it renders fresh screenshots into `site/public/screens`, swaps the .dmg in `site/public`, sets the version in `site/app/brand.ts`, writes the update feed `site/public/appcast.xml`, and pushes that to main, which Vercel deploys.

Automatic updates need a one-time setup on a Mac, from the repo folder, with the GitHub CLI signed in:

```
./scripts/setup-updates.sh
```

It makes the update signing key and a self-signed code signing certificate and saves them only as GitHub secrets (`SPARKLE_PRIVATE_KEY`, `CODESIGN_P12`, `CODESIGN_PASSWORD`) plus the `SPARKLE_PUBLIC_KEY` variable, with a backup of the key in your login Keychain. Releases after that are signed the same way every time, check for updates on launch and every 3 hours, download quietly, and install when you quit or pick Restart to Update in the menu bar. The stable signature is what lets macOS keep Accessibility and Screen Recording permissions across updates.

Without them the release still works; that build just doesn't check for updates.

## Website

`site/` is a one-page Next.js site for the app (the notch pictures on it are HTML and CSS illustrations, not screenshots), deployed on Vercel at https://goldennotch.veermickey.com (project root directory `site`, deploys on every push to `main`). The name, tagline, URL and version live in `site/app/brand.ts`. The download is `site/public/GoldenNotch-<version>.dmg`: after a new release, put the new .dmg in `site/public/` as `GoldenNotch-<version>.dmg`, delete the old one and bump `VERSION` in `brand.ts`; `/GoldenNotch.dmg` redirects to the newest.

```bash
cd site && npm install && npm run dev
```

## Build and run from source

Requirements: macOS 13 Ventura or later (Buddy's screenshots need macOS 14 Sonoma or later), and Xcode 15 or later (or the Xcode Command Line Tools with Swift 5.9+).

```bash
git clone https://github.com/veermshah/notch-shelf.git
cd notch-shelf
./scripts/build-app.sh
open "build/GoldenNotch.app"
```

The script builds a release binary with `swift build`, wraps it in `build/GoldenNotch.app` with an Info.plist (menu bar only, permission texts), and signs it ad hoc so it runs locally. To keep it, drag the app into `/Applications`, then turn on Open at login in Settings.

To work on it in Xcode: `open Package.swift`, then Run. Running from Xcode skips the Info.plist, so permission prompts (location, microphone, camera) may not appear there; use the built app for those.

## Shortcuts

| Shortcut | Does |
| --- | --- |
| Control-Option-N | Open or close the panel (stays open until you press it again) |
| Control and Option, or Command and Option (hold) | Talk to Buddy; let go to ask. Pressing another key during the hold counts as a shortcut instead |
| Hold Control-Option-Command | Circle to search (with Buddy on) |
| Control-Option-B | Turn hands-free on or off (with Buddy on) |
| Control-Option-P | Start the teleprompter, then play or pause it. While it's showing, Space pauses, ↑ and ↓ move by a few lines, ← and → change the speed, Esc closes |
| Control-Option-← / → | Snap the front window to the left or right half (snapping on) |
| Control-Option-↑ / ↓ | Full screen, or centered |
| Control-Option-D / F / G | Left, middle or right third |
| Control-Option-E / T | Left or right two thirds |

## How it works

- `NotchPanel` is a borderless, non-activating `NSPanel` over the notch, above the menu bar, on every Space and over full screen apps. The window is resized to exactly the visible shape so it never blocks clicks on menu bar icons.
- The notch size comes from `NSScreen.safeAreaInsets` and the auxiliary top areas. Macs without a notch get a thin lip at the top center.
- The pointer position is polled about 12 times a second (no permissions needed). Global shortcuts use Carbon's `RegisterEventHotKey`.
- Battery: IOKit power sources. Music: AppleScript through `osascript`, only for players that are already running. Calendar: EventKit. Clipboard: `NSPasteboard` change count. Screenshots: ScreenCaptureKit. Voice: `SFSpeechRecognizer` (on-device). Claude: the Messages API over HTTPS with streaming.

## Ideas borrowed from other notch apps

Feature ideas (not code) came from [Sapphire](https://sapphire-app.tech) (AGPL v3), [boring.notch](https://github.com/TheBoredTeam/boring.notch), [Atoll](https://github.com/Ebullioscopic/Atoll) (GPL v3), [NotchDrop](https://github.com/Lakr233/NotchDrop) (MIT), [mew-notch](https://github.com/monuk7735/mew-notch) (GPL v3) and [Clicky](https://github.com/farzaa/clicky) (MIT). Buddy's way of working the Mac follows OpenAI's Skydive, with ideas from its open source versions: [Skyfall](https://github.com/joshdeanski/skyfall), [Benson](https://github.com/perryraskin/benson), [Freefall](https://github.com/walidboulanouar/freefall) and [TipTour](https://github.com/milind-soni/tiptour-macos) (all MIT). No source code, text or images were copied from any of them. Sapphire's AGPL license would require this app to be open source under the same license, so only its ideas are used.

How GoldenNotch covers Sapphire's feature list:

| Sapphire feature | GoldenNotch |
| --- | --- |
| Live activities around the notch | Done |
| File shelf with AirDrop | Done |
| Music widget (art, scrubbing, controls) | Done for Music and Spotify, and for any other app (YouTube in a browser, podcasts) through the bundled [mediaremote-adapter](Vendor/mediaremote-adapter); lyrics saved in Apple Music, and lyrics that follow the song from lrclib.net if you turn them on. No waveforms or "recommended tracks" |
| Weather | Done |
| Calendar grid and event alerts | Done |
| Quick notes | Done |
| Clipboard history | Done (up to 500 items, saved on this Mac) |
| Mirror camera | Done |
| Caffeinate | Done |
| 20-20-20 eye breaks | Done |
| Bluetooth fast connect and connect notices | Done |
| Shortcuts | Done |
| Snap zones | Done, except custom layouts: drag a window to the notch for halves, thirds, two thirds or full, or use the keyboard shortcuts, which also center |
| Ask about your screen (Blip Live, Gemini) | Done with Claude: Buddy, by voice or typing |
| Circle to search | Done (sends the circled area to Claude) |
| Volume HUD with Spotify controls | Mostly: volume, brightness and keyboard light show in the notch in place of the macOS pop-ups, once you turn it on and allow Accessibility. No Spotify controls in it |
| Multi audio (per-app volume and EQ, multi-device) | Partly: output device switching, and a volume slider for each app playing sound (macOS 14.2 or later). No EQ, and no playing to several devices at once |
| Battery management | Partly: health, cycle count and time left. An 80% charge limit needs a privileged helper that writes to the SMC, which is risky to ship unsigned |
| Notch banner notifications | Partly: GoldenNotch's own alerts drop down from the notch. Other apps' notifications have no public API |
| Agent that acts across your apps (Blip) | Done with Claude: Buddy clicks and types for you when you ask, once you turn on "Let Buddy use the mouse and keyboard" |
| Face ID unlock | Skipped: unlocking macOS from an app means replacing the login authorization, which would weaken security |
| Sports and finance live activities | Skipped: needs a licensed live data feed (paid), and would add network requests |
| Brightness boost (XDR headroom) | Skipped: needs an always-on EDR overlay that can wash out the display and drain the battery |
| Android Nearby Share | Skipped: a large protocol to implement and maintain |
| Lock screen widgets | Partly: an experimental player, off by default. macOS has no public API for the lock screen, so an update may stop it working, and there are no other widgets |
| Menu bar customization | Skipped: hiding other apps' menu bar icons needs private window server tricks |

## Known gaps

- Compiles and passes its tests on a GitHub macOS 15 runner, but much of it has only been tried there, not on a MacBook. Expect to tune the look, hover feel, drag and drop, and the music, Buddy, Bluetooth, snapping and circle to search flows.
- lrclib.net doesn't have lyrics for every song.
- The brightness and keyboard light keys, the recording sign and the lock screen player use macOS calls Apple doesn't document, so an update may stop them.
- Dragging a file out of the shelf leaves it on the shelf; remove it with the x, Clear, or the expiry setting.
- Rebuilding changes the ad hoc signature, so macOS may ask again for permissions (and the Keychain may ask once before reading the API key) after a rebuild.
- If Control-Option-N is already used by another app, the shortcut won't register.
- Buddy's hold-to-talk reads only which modifier keys are down, so it needs no Accessibility or Input Monitoring permission. Hold for about a third of a second; a quick Control-Option shortcut won't trigger it.
