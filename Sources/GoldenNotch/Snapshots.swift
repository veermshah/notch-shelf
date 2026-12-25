import AppKit
import CoreAudio
import SwiftUI

/// True only while `--render-snapshots` is running, so views don't reload real data over the samples.
enum SnapshotMode {
    nonisolated(unsafe) static var isActive = false
}

/// Renders the real notch views with sample data to PNG files, for screenshots of the app.
/// Run as `GoldenNotch --render-snapshots <folder>`. Nothing here runs in normal use.
///
/// Each scene is written twice, by two renderers, because neither handles every control:
/// `<name>-window.png` draws the view in an offscreen window (keeps text fields, menus and scroll views),
/// `<name>-swiftui.png` uses SwiftUI's ImageRenderer (sharp at 2x, but skips AppKit-backed controls).
@MainActor
enum SnapshotRenderer {
    static func run(outputFolder: String) {
        SnapshotMode.isActive = true
        let out = URL(fileURLWithPath: outputFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        // The panel renders with the opt-in features turned on, as they look in use. These sit in
        // macOS's in-memory argument domain, so nothing is saved to the real settings.
        var shown: [String: Any] = ["units": "fahrenheit", Prefs.Extra.agentsEnabled: true]
        for key in [Prefs.Key.calendarEnabled, Prefs.Key.clipboardEnabled, Prefs.Key.bluetoothEnabled,
                    Prefs.Key.buddyEnabled, Prefs.Key.eyeBreaks, Prefs.Key.showMusic, Prefs.Key.buddyIncludeScreen] {
            shown[key] = true
        }
        shown[Prefs.Key.units] = "fahrenheit"
        UserDefaults.standard.setVolatileDomain(shown, forName: UserDefaults.argumentDomain)
        let services = makeServices()
        let model = NotchViewModel()
        model.hasNotch = true
        model.notchSize = CGSize(width: 185, height: 32)
        model.topInset = 32

        func root() -> some View {
            NotchRootView(model: model, services: services, openSettings: {})
        }

        // Collapsed live activities. The frame is the collapsed size, so the PNG is just the notch.
        let collapsed: [(String, NotchActivity)] = [
            ("closed-music", NotchActivity(symbol: "music.note", tint: .accent, showsBars: true, showsArtwork: true)),
            ("closed-track-change", NotchActivity(symbol: "music.note", tint: .accent, wide: true, showsBars: true, showsArtwork: true, detail: "Midnight Static", subtitle: "Harbor Lights")),
            ("closed-timer", NotchActivity(symbol: "timer", text: "17:42", tint: .info, kind: .timer)),
            ("closed-event", NotchActivity(symbol: "calendar", text: "Now", tint: .needsYou, wide: true, detail: "Design review", kind: .events)),
            ("closed-volume", NotchActivity(symbol: "speaker.wave.2.fill", tint: .white, wide: true, level: 0.62)),
            ("closed-brightness", SystemHUD.activity(for: .brightness(0.75))),
            ("closed-download", DownloadWatcher.activity(for: [.init(name: "Xcode_16.4.xip", fraction: 0.42)]) ?? NotchActivity(symbol: "arrow.down")),
            ("closed-lyrics", NotchActivity(symbol: "music.note", tint: .accent, showsBars: true, showsArtwork: true, detail: "Midnight on the overpass, the signal coming through", kind: .music)),
            ("closed-focus", NotchActivity(symbol: "moon.fill", text: "Focus on", tint: .purple, wide: true, kind: .status)),
            ("closed-recording", NotchActivity(symbol: "record.circle", text: "Recording", tint: .red, wide: true, kind: .status)),
            ("closed-charging", NotchActivity(symbol: "bolt.fill", text: "84%", tint: .green, wide: true, level: 0.84)),
            ("closed-airpods", NotchActivity(symbol: "airpodspro", text: "85%", tint: .info, wide: true, level: 0.85, detail: "Veer's AirPods Pro", subtitle: "L 85 · R 90 · Case 70%", kind: .devices)),
            ("closed-meeting", NotchActivity(symbol: "video.fill", text: "in 4 min", tint: .blue, wide: true, kind: .meeting)),
            ("closed-meeting-soon", NotchActivity(symbol: "video.fill", text: "in 2 min", tint: .blue, wide: true, detail: "Design review", subtitle: "Zoom", kind: .meeting)),
            ("closed-agent-ask", NotchActivity(symbol: ClaudeMark.symbolName, text: "Allow?", tint: .gold, wide: true, detail: "notch-shelf", subtitle: "wants to run a command", kind: .agents, deadline: Date().addingTimeInterval(36), code: "swift build -c release", codeMore: "+ 1 more command", keyHint: "⌃⌥⌘Y Show all   ⌃⌥⌘N Deny")),
            ("closed-agent-ask-short", NotchActivity(symbol: ClaudeMark.symbolName, text: "Allow?", tint: .gold, wide: true, detail: "notch-shelf", subtitle: "wants to run a command", kind: .agents, deadline: Date().addingTimeInterval(36), code: "git status", keyHint: "⌃⌥⌘Y Allow   ⌃⌥⌘N Deny")),
            ("closed-agent-done", NotchActivity(symbol: ClaudeMark.symbolName, text: "Done", tint: .white, wide: true, detail: "notch-shelf", subtitle: "Claude finished", kind: .agents)),
            ("closed-mic", NotchActivity(symbol: "mic.fill", tint: .privacy, kind: .privacy)),
            ("closed-claude", NotchActivity(symbol: ClaudeMark.symbolName, text: "42% · 18%", tint: .white, wide: true, kind: .claude)),
        ]
        model.isExpanded = false
        for (name, activity) in collapsed {
            model.activity = activity
            render(root(), size: model.collapsedSize, name: name, into: out)
        }
        // The same ask on a display without a notch.
        model.hasNotch = false
        model.activity = collapsed.first { $0.0 == "closed-agent-ask" }?.1
        render(root(), size: model.collapsedSize, name: "closed-agent-ask-nonotch", into: out)
        model.hasNotch = true

        // The light behind the notch while Buddy talks: between words, talking, at its loudest.
        for (name, level) in [("quiet", 0.08), ("talking", 0.55), ("loud", 1)] as [(String, Float)] {
            render(GlowView.Preview(level: level), size: CGSize(width: 520, height: 180), name: "glow-\(name)", into: out)
        }
        render(GlowView.Preview(level: 0.6, width: 376, isLight: true), size: CGSize(width: 520, height: 180), name: "glow-wide-light", into: out)

        // The mic dot riding along with another activity.
        model.micInUse = true
        model.activity = NotchActivity(symbol: "timer", text: "17:42", tint: .info, kind: .timer)
        render(root(), size: model.collapsedSize, name: "closed-timer-mic", into: out)
        model.micInUse = false

        // Every tab of the open panel. The frame matches the real window: the panel plus room for its shadow.
        model.isExpanded = true
        model.activity = nil
        let pad = NotchViewModel.shadowPad
        let panelSize = CGSize(width: model.expandedSize.width + pad * 2, height: model.expandedSize.height + pad)
        model.tabs = NotchTab.allCases.filter { $0 != .agents }
        for tab in NotchTab.allCases {
            // The Coding agents tab only appears once it's turned on, so show it as it looks then.
            model.tabs = tab == .agents ? NotchTab.allCases : NotchTab.allCases.filter { $0 != .agents }
            model.tab = tab
            // Buddy with a conversation and Agents with a request waiting get the taller panel.
            model.roomyTabs = [.buddy, .agents]
            model.fitted = [.buddy: 280]
            // Fresh, or its time to answer has run out by now.
            services.agents.preview(sessions: services.agents.sessions, request: (tool: "Bash", detail: "swift build -c release && ./scripts/make-dmg.sh"), receivedAgo: 24)
            if let request = services.agents.requests.first {
                model.fitted[.agents] = RequestCard.height(for: request, width: model.expandedSize.width, hasSessions: true)
            }
            let size = CGSize(width: panelSize.width, height: model.expandedSize.height + pad)
            render(root(), size: size, name: "open-\(tab.rawValue)", into: out)
            model.roomyTabs = []
        }
        // Lyrics that follow the song, with the taller panel they get.
        if let track = services.nowPlaying.track {
            LyricsService.shared.preview(lrc: sampleLyrics, track: track)
            LyricsService.shared.isShown = true
            model.tab = .music
            model.roomyTabs = [.music]
            render(root(), size: CGSize(width: panelSize.width, height: model.expandedSize.height + pad), name: "open-music-lyrics", into: out)
            model.roomyTabs = []
            LyricsService.shared.isShown = false
        }
        // The other side of the Timer section, and a level over the open panel.
        let stopwatch = Stopwatch.shared
        stopwatch.toggle(at: Date().addingTimeInterval(-94.3))
        stopwatch.lap(at: Date().addingTimeInterval(-61))
        stopwatch.lap(at: Date().addingTimeInterval(-28.6))
        stopwatch.toggle()
        shown["timerCard"] = "stopwatch"
        shown["timerSideCard"] = "world"
        shown[Prefs.Extra.worldClocks] = "Europe/London,Asia/Kolkata,Asia/Tokyo"
        UserDefaults.standard.setVolatileDomain(shown, forName: UserDefaults.argumentDomain)
        model.tab = .timer
        render(root(), size: panelSize, name: "open-timer-stopwatch", into: out)
        stopwatch.reset()
        model.tab = .home
        model.activity = SystemHUD.activity(for: .volume(0.56, muted: false))
        render(root(), size: panelSize, name: "open-home-volume", into: out)
        model.activity = nil
        render(SnapZones.preview(hovered: .rightHalf), size: SnapZones.size, name: "snap-zones", into: out)
        render(LockScreenPlayer.preview(services.nowPlaying), size: LockScreenPlayer.size, name: "lock-screen-player", into: out)

        // The shelf's Recently Removed list.
        model.tab = .shelf
        model.shelfShowsRecent = true
        render(root(), size: panelSize, name: "open-shelf-recent", into: out)
        model.shelfShowsRecent = false

        // Every section as a grid, in place of the open one.
        model.tabs = NotchTab.allCases.filter { $0 != .agents }
        model.showingSections = true
        render(root(), size: panelSize, name: "open-sections", into: out)
        render(BuddyCompanion.preview("Asking without the screen. To let Claude see it, turn on GoldenNotch in System Settings, then quit and reopen it."), size: BuddyCompanion.size, name: "buddy-bubble-long", into: out)
        render(BuddyCompanion.preview("Click Save."), size: BuddyCompanion.size, name: "buddy-bubble-short", into: out)
        let calc = GraphCalcModel()
        for key in ["y=", "xtn", "sq", "sub", "4", "enter", "sin", "xtn", "rparen", "trace", "right", "2nd", "trace", "2"] { calc.press(key) }
        render(GraphCalcView(model: calc, close: {}), size: CGSize(width: 340, height: 700), name: "graph-calculator", into: out)
        let sums = GraphCalcModel()
        for key in ["3", "0", "div", "1", "0", "0", "mul", "5", "0", "div", "1", "5", "0", "enter", "2nd", "sq", "2", "rparen", "enter", "sin", "2nd", "pow", "div", "6", "2nd"] { sums.press(key) }
        render(GraphCalcView(model: sums, close: {}), size: CGSize(width: 340, height: 700), name: "graph-calculator-home", into: out)
        let menu = GraphCalcModel()
        menu.press("math")
        render(GraphCalcView(model: menu, close: {}), size: CGSize(width: 340, height: 700), name: "graph-calculator-menu", into: out)
        model.showingSections = false
        model.tab = .home

        // Buddy walking through steps: the bar replaces the text field.
        let savedTurns = services.buddy.turns
        model.roomyTabs = [.buddy]
        services.buddy.preview(turns: [
            .init(isUser: true, text: "How do I export this as a PDF?", usedScreen: true, appName: "Keynote"),
            .init(isUser: false, text: "Three clicks.\nOpen the File menu.\nChoose Export To, then PDF.\nClick Next, then Export."),
        ], walkthroughStep: 1)
        model.tab = .buddy
        render(root(), size: CGSize(width: panelSize.width, height: model.expandedSize.height + pad), name: "open-buddy-walkthrough", into: out)
        model.roomyTabs = []
        services.buddy.endWalkthrough()
        // Buddy waiting for a yes, and what it draws on the screen.
        services.buddy.preview(turns: [
            .init(isUser: true, text: "Tell Sam I'm running ten minutes late", appName: "Messages"),
            .init(isUser: false, text: "Send \"Running about ten minutes late, sorry!\" to Sam?"),
        ], review: "Send \"Running about ten minutes late, sorry!\" to Sam?")
        render(root(), size: panelSize, name: "open-buddy-review", into: out)
        // Before the first question, and while it hears you.
        services.buddy.preview(turns: [])
        render(root(), size: panelSize, name: "open-buddy-welcome", into: out)
        services.buddy.preview(turns: [.init(isUser: true, text: "Make the title blue instead", usedScreen: true, appName: "Keynote"), .init(isUser: false, text: "Done. It's the same blue as the logo now.")],
                               hearing: "and move it a little to the left")
        render(root(), size: panelSize, name: "open-buddy-listening", into: out)
        services.buddy.preview(turns: savedTurns)
        let board = CGRect(x: 0, y: 0, width: 1000, height: 560)
        render(DrawingBoard.preview([
            ScreenMark(kind: .circle, from: CGPoint(x: 80, y: 500), to: CGPoint(x: 190, y: 470), label: "Export"),
            ScreenMark(kind: .box, from: CGPoint(x: 300, y: 430), to: CGPoint(x: 620, y: 250), label: "This quarter", tint: .blue),
            ScreenMark(kind: .arrow, from: CGPoint(x: 860, y: 180), to: CGPoint(x: 640, y: 330), label: "Sales start falling here", tint: .red),
            ScreenMark(kind: .text, from: CGPoint(x: 180, y: 150), to: CGPoint(x: 180, y: 150), label: "⌘E does the same", tint: .white),
        ], in: board).background(Color(white: 0.55)), size: board.size, name: "buddy-drawings", into: out)
        model.tab = .home

        // The teleprompter strip, paused partway into a script.
        let prompter = services.prompter
        prompter.preview(script: "Hi everyone, thanks for joining. Today I want to show you three things we shipped this week.\n\nFirst, the notch now counts down to your next call, so you can join with one click.\n\nSecond, Claude Code can ask for permission right here, without switching windows.", offset: 30)
        render(PrompterView(prompter: prompter), size: CGSize(width: prompter.width, height: TeleprompterController.height), name: "prompter", into: out)

        // The clipboard history window, like Raycast's, with a text item selected and with its Actions menu open.
        let clipPanel = ClipboardPanelController(clipboard: services.clipboard)
        render(clipPanel.snapshotView(target: "Claude", selected: 1), size: CGSize(width: 800, height: 500), name: "clipboard-panel", into: out, transparent: false)
        render(clipPanel.snapshotView(target: "Claude", selected: 1, actions: true), size: CGSize(width: 800, height: 500), name: "clipboard-panel-actions", into: out, transparent: false)

        // The menu bar the composites sit under, drawn with the system font and symbols.
        render(MenuBarStrip(), size: CGSize(width: 1512, height: 32), name: "menubar", into: out)

        // Every step of the welcome tour with the real first-run defaults, except Buddy switched on to show its setup.
        UserDefaults.standard.setVolatileDomain([Prefs.Key.buddyEnabled: true, Prefs.Key.units: "fahrenheit"], forName: UserDefaults.argumentDomain)
        let noKey = OnboardingView(
            weather: services.weather,
            calendar: services.calendar,
            buddy: BuddyController(),
            bluetooth: services.bluetooth,
            onFinish: {},
            startAt: .buddy
        )
        .environment(\.colorScheme, .dark)
        render(noKey, size: CGSize(width: 700, height: 560), name: "onboarding-buddy-nokey", into: out, transparent: false, settle: 1.0)
        for step in OnboardingView.Step.allCases {
            let onboarding = OnboardingView(
                weather: services.weather,
                calendar: services.calendar,
                buddy: services.buddy,
                bluetooth: services.bluetooth,
                onFinish: {},
                startAt: step
            )
            .environment(\.colorScheme, .dark)
            let name = step == .welcome ? "onboarding-welcome" : "onboarding-\(step)"
            render(onboarding, size: CGSize(width: 700, height: 560), name: name, into: out, transparent: false, settle: step == .welcome ? 2.0 : 1.0)
        }

        // The newer Settings tabs.
        let settings: [(String, AnyView)] = [
            ("settings-general", AnyView(SettingsView(weather: services.weather, calendar: services.calendar, buddy: services.buddy, bluetooth: services.bluetooth, dataFolder: FileManager.default.temporaryDirectory, onShelfRetentionChange: {}, agents: services.agents, updates: UpdateService(), category: .general))),
            ("settings-notch", AnyView(SettingsView(weather: services.weather, calendar: services.calendar, buddy: services.buddy, bluetooth: services.bluetooth, dataFolder: FileManager.default.temporaryDirectory, onShelfRetentionChange: {}, agents: services.agents, updates: UpdateService(), category: .notch))),
            ("settings-sound", AnyView(SettingsView(weather: services.weather, calendar: services.calendar, buddy: services.buddy, bluetooth: services.bluetooth, dataFolder: FileManager.default.temporaryDirectory, onShelfRetentionChange: {}, agents: services.agents, updates: UpdateService(), category: .sound))),
            ("settings-tools", AnyView(SettingsView(weather: services.weather, calendar: services.calendar, buddy: services.buddy, bluetooth: services.bluetooth, dataFolder: FileManager.default.temporaryDirectory, onShelfRetentionChange: {}, agents: services.agents, updates: UpdateService(), category: .tools))),
            ("settings-layout", AnyView(SettingsView(weather: services.weather, calendar: services.calendar, buddy: services.buddy, bluetooth: services.bluetooth, dataFolder: FileManager.default.temporaryDirectory, onShelfRetentionChange: {}, agents: services.agents, updates: UpdateService(), category: .layout))),
            ("settings-displays", AnyView(SettingsView(weather: services.weather, calendar: services.calendar, buddy: services.buddy, bluetooth: services.bluetooth, dataFolder: FileManager.default.temporaryDirectory, onShelfRetentionChange: {}, agents: services.agents, updates: UpdateService(), category: .displays))),
            ("settings-agents", AnyView(SettingsView(weather: services.weather, calendar: services.calendar, buddy: services.buddy, bluetooth: services.bluetooth, dataFolder: FileManager.default.temporaryDirectory, onShelfRetentionChange: {}, agents: services.agents, updates: UpdateService(), category: .agents))),
        ]
        for (name, view) in settings {
            render(view.environment(\.colorScheme, .dark).background(Color(white: 0.13)), size: CGSize(width: 780, height: 640), name: name, into: out, transparent: false)
        }

        print("Rendered snapshots to \(out.path)")
    }

    // MARK: Rendering

    private static func render<V: View>(_ view: V, size: CGSize, name: String, into folder: URL, transparent: Bool = true, settle: TimeInterval = 0.8) {
        let content = view.frame(width: size.width, height: size.height)

        // 1. Offscreen window, captured with cacheDisplay into a 2x bitmap.
        let hosting = NSHostingView(rootView: content)
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = RetinaWindow(
            contentRect: CGRect(x: -4000, y: -4000, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = !transparent
        window.backgroundColor = transparent ? .clear : .black
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = hosting
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(settle))
        hosting.layoutSubtreeIfNeeded()
        hosting.display()

        if let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * 2),
            pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) {
            rep.size = size
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            write(rep, to: folder.appendingPathComponent("\(name)-window.png"))
        }
        window.orderOut(nil)

        // 2. SwiftUI's own renderer at 2x.
        let renderer = ImageRenderer(content: content.environment(\.colorScheme, .dark))
        renderer.scale = 2
        renderer.isOpaque = !transparent
        if let cg = renderer.cgImage {
            write(NSBitmapImageRep(cgImage: cg), to: folder.appendingPathComponent("\(name)-swiftui.png"))
        }
    }

    private static func write(_ rep: NSBitmapImageRep, to url: URL) {
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url)
        }
    }

    // MARK: Sample data

    private static let sampleLyrics = """
    [01:04.00] Static on the radio, the city's half asleep
    [01:11.20] I keep your frequency, the one I couldn't keep
    [01:19.40] Midnight on the overpass, the signal coming through
    [01:27.80] Every song is someone else, and every one is you
    [01:36.00] So turn it up, turn it up
    """

    static func makeServices() -> NotchServices {
        let now = Date()
        let calendar = Calendar.current
        func today(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        }

        let shelf = ShelfStore()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("brimstash-samples", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = ["Q4 roadmap.pdf", "hero-shot.png", "Pitch deck.key", "invoice-1142.pdf", "notes.md", "GoldenNotch-0.5.0.dmg"]
        let recentFiles = ["Contract draft v3.docx", "logo-final.svg"].map { file -> ShelfItem in
            let url = folder.appendingPathComponent(file)
            FileManager.default.createFile(atPath: url.path, contents: Data("sample".utf8))
            return ShelfItem(id: UUID(), path: url.path, bookmark: nil, addedAt: now)
        }
        shelf.preview(files.enumerated().map { index, file in
            let url = folder.appendingPathComponent(file)
            FileManager.default.createFile(atPath: url.path, contents: Data("sample".utf8))
            return ShelfItem(id: UUID(), path: url.path, bookmark: nil, addedAt: now.addingTimeInterval(Double(-index * 600)))
        }, recent: recentFiles)

        let battery = BatteryMonitor()
        var state = BatteryMonitor.State()
        state.hasBattery = true
        state.percent = 84
        state.minutesToEmpty = 310
        state.cycleCount = 212
        state.healthPercent = 94
        state.temperatureCelsius = 31
        battery.preview(state)

        let weather = WeatherService()
        weather.preview(.init(temperature: 64, high: 68, low: 55, code: 2, isDay: true, place: "San Francisco", fetchedAt: now))

        let nowPlaying = NowPlayingService()
        let art = albumArt()
        nowPlaying.preview(
            track: .init(player: .music, title: "Midnight Static", artist: "Harbor Lights", album: "Low Tide Radio",
                         isPlaying: true, position: 83, duration: 214, fetchedAt: now),
            artwork: art,
            accent: NSColor(calibratedRed: 0.98, green: 0.45, blue: 0.55, alpha: 1),
            lyrics: "Static on the radio, the city's half asleep\nI keep your frequency, the one I couldn't keep\nMidnight on the overpass, the signal coming through\nEvery song is someone else, and every one is you"
        )

        let cal = CalendarService()
        let blue = NSColor.systemBlue, purple = NSColor.systemPurple, orange = NSColor.systemOrange
        cal.preview(events: [
            .init(id: "1", title: "Design review", start: now.addingTimeInterval(4 * 60), end: now.addingTimeInterval(49 * 60), isAllDay: false, color: purple, meetingURL: URL(string: "https://zoom.us/j/0000000000")),
            .init(id: "2", title: "Lunch with Sam", start: today(12, 30), end: today(13, 30), isAllDay: false, color: orange),
            .init(id: "3", title: "Ship 0.5 release notes", start: today(15, 0), end: today(15, 30), isAllDay: false, color: blue),
            .init(id: "4", title: "Gym", start: today(18, 0), end: today(19, 0), isAllDay: false, color: NSColor.systemGreen),
        ], busyDays: [3, 4, 9, 12, 16, 17, 22, 25, calendar.component(.day, from: now)])

        let clipboard = ClipboardHistory()
        var clips: [ClipboardHistory.Entry] = [
            .init(text: "Thanks, I'll send the signed contract by Friday.", date: now.addingTimeInterval(-86400), sourceApp: "Mail", pinned: true),
            .init(text: "Image, 1440 by 900", date: now.addingTimeInterval(-20), sourceApp: "Screenshot", kind: .image, imageData: art.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }),
            .init(text: "git push -u origin release/0.5", date: now.addingTimeInterval(-40), sourceApp: "Terminal"),
            .init(text: folder.appendingPathComponent("Q4 roadmap.pdf").path, date: now.addingTimeInterval(-120), sourceApp: "Finder", kind: .file),
            .init(text: "https://goldennotch.veermickey.com", date: now.addingTimeInterval(-300), sourceApp: "Safari"),
            .init(text: "Can we move the design review to 11?", date: now.addingTimeInterval(-900), sourceApp: "Messages"),
            .init(text: "#FF7389", date: now.addingTimeInterval(-1800), sourceApp: "Figma"),
            .init(text: "let panel = NotchPanel(contentRect: frame)", date: now.addingTimeInterval(-3600), sourceApp: "Xcode"),
            .init(text: "1600 Amphitheatre Pkwy", date: now.addingTimeInterval(-7200), sourceApp: "Maps"),
            .init(text: "nvidia-smi", date: now.addingTimeInterval(-86400 - 3600), sourceApp: "Terminal"),
            .init(text: "https://github.com/veermshah", date: now.addingTimeInterval(-86400 - 7200), sourceApp: "Safari"),
        ]
        clips.insert(.init(text: "$ cd ~/projects/notch-shelf && swift build -c release\nBuilding for production...\n[412/412] Linking GoldenNotch\nBuild complete! (38.21s)\n$ ./scripts/build-app.sh\nSigned build/GoldenNotch.app", date: now.addingTimeInterval(-8), sourceApp: "Terminal"), at: 1)
        let bundles = ["Mail": "com.apple.mail", "Terminal": "com.apple.Terminal", "Finder": "com.apple.finder", "Safari": "com.apple.Safari",
                       "Messages": "com.apple.MobileSMS", "Maps": "com.apple.Maps", "Xcode": "com.apple.dt.Xcode", "Screenshot": "com.apple.screenshot.launcher"]
        for index in clips.indices {
            clips[index].sourceBundle = clips[index].sourceApp.flatMap { bundles[$0] }
        }
        var key = ClipboardHistory.Entry(text: "sk-example-NOTAREALKEY-0000000000000000wXyZ", date: now.addingTimeInterval(-600), sourceApp: "Safari", kind: .text)
        key.isSecret = true
        key.sourceBundle = "com.apple.Safari"
        clips.insert(key, at: 4)
        clips[1].copies = 3
        clips[1].firstDate = now.addingTimeInterval(-5400)
        clipboard.preview(clips)

        let timer = TimerService()
        timer.preview(total: 25 * 60, remaining: 17 * 60 + 42)

        let buddy = BuddyController()
        buddy.preview(turns: [
            .init(isUser: true, text: "What does this error in my terminal mean?", usedScreen: true, appName: "Ghostty"),
            .init(isUser: false, text: "It says the build can't find the module CoreAudio. Add it to linkerSettings in Package.swift, next to AppKit, then build again. I pointed at the line it's complaining about."),
            .init(isUser: true, text: "Done, it builds now. Thanks!"),
            .init(isUser: false, text: "Nice. The warning below it is harmless, it's just a deprecated API on macOS 14."),
        ])

        let caffeinate = CaffeinateService()
        caffeinate.preview(endsAt: now.addingTimeInterval(3600))
        let eyeBreak = EyeBreakService()
        eyeBreak.preview(nextBreak: now.addingTimeInterval(12 * 60))

        let notes = NotesStore(folder: folder)
        let startOfToday = Calendar.current.startOfDay(for: Date())
        ClaudeUsage.shared.preview([210, 340, 120, 0, 480, 390, 260].enumerated().map { offset, k in
            var day = ClaudeUsage.Day(date: Calendar.current.date(byAdding: .day, value: offset - 6, to: startOfToday) ?? startOfToday)
            day.replies = k / 3
            day.input = k * 900
            day.output = k * 1_400
            day.cacheWrite = k * 2_100
            day.cacheRead = k * 30_000
            return day
        }, limits: .init(session: 0.42, sessionResets: now.addingTimeInterval(7200), week: 0.18, weekResets: now.addingTimeInterval(4 * 86400), fetchedAt: now))
        CodexUsage.shared.preview([40, 0, 95, 130, 20, 0, 75].enumerated().map { offset, k in
            var day = CodexUsage.Day(date: Calendar.current.date(byAdding: .day, value: offset - 6, to: startOfToday) ?? startOfToday)
            day.replies = k / 4
            day.tokens = k * 2_600
            return day
        }, limits: .init(list: [
            .init(used: 0.31, windowMinutes: 300, resets: now.addingTimeInterval(3 * 3600 + 900)),
            .init(used: 0.78, windowMinutes: 10080, resets: now.addingTimeInterval(2 * 86400 + 5 * 3600)),
        ], plan: "plus", asOf: now.addingTimeInterval(-240)))
        TodoStore.shared.preview([
            .init(title: "Send the demo video to the team"),
            .init(title: "Book a dentist appointment"),
            .init(title: "Pick up oat milk and lemons"),
            .init(title: "Reply to the landlord about the boiler", done: true, doneAt: Date()),
        ])
        notes.text = "GoldenNotch 0.5\n- check volume HUD on external display\n- try circle search on a PDF\n- record the demo for the site\n\nGroceries: coffee, oat milk, lemons"

        let audio = AudioService()
        audio.preview(outputs: [
            .init(id: 1, name: "MacBook Pro Speakers", transport: kAudioDeviceTransportTypeBuiltIn),
            .init(id: 2, name: "Veer's AirPods Pro", transport: kAudioDeviceTransportTypeBluetooth),
            .init(id: 3, name: "Studio Display", transport: kAudioDeviceTransportTypeUSB),
        ], selected: 2, volume: 0.62)

        let bluetooth = BluetoothService()
        bluetooth.preview([
            .init(id: "a", name: "Veer's AirPods Pro", isConnected: true, symbol: "airpodspro"),
            .init(id: "b", name: "Magic Keyboard", isConnected: true, symbol: "keyboard"),
            .init(id: "c", name: "MX Master 3S", isConnected: false, symbol: "computermouse"),
        ])

        let shortcuts = ShortcutsService()
        shortcuts.preview(["Focus for an hour", "Log water", "Resize screenshots", "Start meeting notes", "Home lights off"])

        let agents = AgentCenter()
        agents.preview(sessions: [
            .init(id: "s1", project: "notch-shelf", folder: "~/code/notch-shelf", state: .waiting, updatedAt: now, terminal: "com.mitchellh.ghostty"),
            .init(id: "s2", project: "portfolio", folder: "~/code/portfolio", state: .working, updatedAt: now.addingTimeInterval(-40), terminal: "com.apple.Terminal"),
            .init(id: "s3", project: "dotfiles", folder: "~/dotfiles", state: .idle, updatedAt: now.addingTimeInterval(-900), terminal: "com.apple.Terminal"),
        ], request: (tool: "Bash", detail: "swift build -c release && ./scripts/make-dmg.sh"), receivedAgo: 24)

        let meeting = MeetingService()
        meeting.preview(.init(id: "1", title: "Design review", start: now.addingTimeInterval(4 * 60), url: URL(string: "https://zoom.us/j/0000000000")!, service: "Zoom"))

        let devices = DeviceBatteryService()
        devices.preview([
            "Veer's AirPods Pro": .init(left: 85, right: 90, caseLevel: 70),
            "Magic Keyboard": .init(main: 62),
        ])

        let services = NotchServices(
            shelf: shelf, battery: battery, weather: weather, nowPlaying: nowPlaying, calendar: cal,
            clipboard: clipboard, timer: timer, buddy: buddy, caffeinate: caffeinate, eyeBreak: eyeBreak,
            notes: notes, audio: audio, bluetooth: bluetooth, shortcuts: shortcuts,
            agents: agents, meeting: meeting, devices: devices, prompter: TeleprompterController()
        )
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.prefix(2)
        services.appVolumes.preview(apps.enumerated().map { index, app in
            .init(id: app.bundleIdentifier ?? "\(index)", name: app.localizedName ?? "App", pid: app.processIdentifier, objects: [], level: index == 0 ? 0.45 : 1)
        })
        return services
    }

    /// A made-up album cover: a sunset gradient with a few circles, drawn in code.
    private static func albumArt() -> NSImage {
        let size = CGSize(width: 300, height: 300)
        return NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [
                NSColor(calibratedRed: 0.16, green: 0.10, blue: 0.35, alpha: 1),
                NSColor(calibratedRed: 0.85, green: 0.30, blue: 0.50, alpha: 1),
                NSColor(calibratedRed: 1.00, green: 0.66, blue: 0.40, alpha: 1),
            ])?.draw(in: rect, angle: 90)
            NSColor(calibratedRed: 1, green: 0.85, blue: 0.55, alpha: 0.9).setFill()
            NSBezierPath(ovalIn: CGRect(x: 95, y: 120, width: 110, height: 110)).fill()
            NSColor(calibratedRed: 0.10, green: 0.06, blue: 0.22, alpha: 0.85).setFill()
            NSBezierPath(rect: CGRect(x: 0, y: 0, width: 300, height: 110)).fill()
            for i in 0..<6 {
                NSColor(calibratedWhite: 1, alpha: 0.12).setFill()
                NSBezierPath(rect: CGRect(x: 0, y: 112 + i * 9, width: 300, height: 3)).fill()
            }
            return true
        }
    }
}

/// A borderless window that reports a 2x backing scale, so layers draw sharp in the capture.
private final class RetinaWindow: NSWindow {
    override var backingScaleFactor: CGFloat { 2 }
}

/// A plain macOS-style menu bar for the composites: Apple menu and app menus on the left,
/// status icons and the clock on the right. The middle stays empty, where the notch is.
private struct MenuBarStrip: View {
    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 20) {
                Image(systemName: "apple.logo").font(.system(size: 14, weight: .medium))
                Text("Finder").font(.system(size: 13, weight: .bold))
                ForEach(["File", "Edit", "View", "Go", "Window", "Help"], id: \.self) { item in
                    Text(item).font(.system(size: 13))
                }
            }
            .padding(.leading, 20)
            Spacer()
            HStack(spacing: 16) {
                Image(systemName: "tray.full.fill")
                Image(systemName: "battery.75percent")
                Image(systemName: "wifi")
                Image(systemName: "magnifyingglass")
                Image(systemName: "switch.2")
                Text("Sun Nov 29  9:41 AM")
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.trailing, 18)
        }
        .foregroundStyle(Color.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.0001))
    }
}
