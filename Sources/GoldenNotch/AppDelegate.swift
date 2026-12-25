import AppKit
import SwiftUI
import UniformTypeIdentifiers
import Combine
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let shelf = ShelfStore()
    private let battery = BatteryMonitor()
    private let weather = WeatherService()
    private let nowPlaying = NowPlayingService()
    private let calendar = CalendarService()
    private let clipboard = ClipboardHistory()
    private lazy var clipboardPanel: ClipboardPanelController = {
        let panel = ClipboardPanelController(clipboard: self.clipboard)
        panel.onOpenSettings = { [weak self] in self?.openSettings() }
        return panel
    }()
    private let timer = TimerService()
    private let caffeinate = CaffeinateService()
    private let eyeBreak = EyeBreakService()
    private let audio = AudioService()
    private let bluetooth = BluetoothService()
    private let shortcuts = ShortcutsService()
    private let agents = AgentCenter()
    private let meeting = MeetingService()
    private let privacy = PrivacyMonitor()
    private let devices = DeviceBatteryService()
    private let prompter = TeleprompterController()
    private let updates = UpdateService()
    private var mirrors: [NotchWindowController] = []
    private let shake = ShakeDetector()
    private lazy var dropSquare = DropSquareController(shelf: shelf)
    private var calendarWatch: AnyCancellable?
    private var updateWatch: AnyCancellable?
    private var updateItem: NSMenuItem?
    private lazy var notes = NotesStore(folder: shelf.dataFolder)
    private lazy var buddy = BuddyController()
    private var buddyCompanion: BuddyCompanion?
    private lazy var snapper = WindowSnapper()
    private lazy var snapZones = SnapZones()
    private lazy var lockScreenPlayer = LockScreenPlayer(nowPlaying: nowPlaying)
    private lazy var circleSearch = CircleSearchController(buddy: buddy)

    private var notchController: NotchWindowController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var pinItem: NSMenuItem?
    private var alwaysOnItem: NSMenuItem?
    private var onCallWatch: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.start()
        // 0.9.10: Bluetooth connect heads-ups are off unless you turn them back on.
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "migrated.bluetoothAlertsOff") {
            defaults.set(false, forKey: Prefs.Key.bluetoothAlerts)
            defaults.set(true, forKey: "migrated.bluetoothAlertsOff")
        }
        EditShortcuts.install()
        let services = NotchServices(
            shelf: shelf,
            battery: battery,
            weather: weather,
            nowPlaying: nowPlaying,
            calendar: calendar,
            clipboard: clipboard,
            timer: timer,
            buddy: buddy,
            caffeinate: caffeinate,
            eyeBreak: eyeBreak,
            notes: notes,
            audio: audio,
            bluetooth: bluetooth,
            shortcuts: shortcuts,
            agents: agents,
            meeting: meeting,
            devices: devices,
            prompter: prompter
        )
        prompter.fallbackText = { [weak self] in self?.notes.text ?? "" }
        let controller = NotchWindowController(services: services)
        controller.onOpenSettings = { [weak self] in self?.openSettings() }
        controller.agentActivity = { [weak self] urgency in self?.agentActivity(urgency) }
        controller.meetingActivity = { [weak self] in self?.meeting.activity }
        controller.start()
        if !SnapshotMode.isActive { buddyCompanion = BuddyCompanion(buddy: buddy) }
        connectBuddy()
        notchController = controller
        servicesForMirrors = services

        agents.onChange = { [weak self] in self?.agentsChanged() }
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
        NotificationCenter.default.addObserver(forName: HotKeySpec.recording, object: nil, queue: .main) { [weak self] note in
            let on = (note.object as? Bool) ?? false
            MainActor.assumeIsolated {
                self?.recordingHotKey = on
                self?.updateClipboardHotKey()
            }
        }
        agents.onRequest = { [weak self] in
            guard let self else { return }
            self.agentsChanged()
            // With a copy on every display, open the one you're looking at.
            let point = NSEvent.mouseLocation
            let target = self.mirrors.first { mirror in
                NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }).map {
                    ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == mirror.screenID
                } ?? false
            } ?? self.notchController
            target?.show(tab: .agents, holdFor: Prefs.agentsTimeout)
        }
        agents.onDone = { [weak controller] session in
            // A reply just finished, so the limits have moved: read them again soon.
            ClaudeUsage.shared.refreshLimits(minInterval: 45)
            controller?.showPeek(NotchActivity(symbol: ClaudeMark.symbolName, text: "Done", tint: .white, wide: true, detail: session.project, subtitle: "Claude finished", kind: .agents), for: 4)
        }
        agents.update()

        meeting.onChange = { [weak controller] in controller?.recomputeActivity() }
        calendarWatch = calendar.$events
            .receive(on: RunLoop.main)
            .sink { [weak self] events in self?.meeting.update(events: events) }
        calendar.onTick = { [weak self] in
            guard let self else { return }
            self.meeting.update(events: self.calendar.events)
        }

        privacy.onChange = { [weak controller] mic, camera in
            guard let controller else { return }
            controller.model.micInUse = mic
            controller.model.cameraInUse = camera
            controller.recomputeActivity()
        }
        privacy.update()
        // Buddy waiting for its name keeps the microphone on all day; the dot is for everybody else.
        onCallWatch = buddy.$isOnCall.removeDuplicates().sink { [weak self] on in self?.privacy.buddyIsOnCall = on }
        updateMirrors()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        setUpStatusItem()
        battery.start()
        if !SnapshotMode.isActive { ClaudeUsage.shared.start() }
        EnergyLog.shared.context = { [weak self] in self?.notchController?.whatIsShowing ?? "no notch window" }
        EnergyLog.shared.start()
        // Which permissions macOS has given this run: the first thing to check when a feature says it lacks one.
        Log.info("permissions", "Accessibility \(AXIsProcessTrusted() ? "on" : "OFF"), Screen Recording \(CGPreflightScreenCaptureAccess() ? "on" : "OFF"), Buddy control \(Prefs.buddyControl ? "on" : "off")")
        weather.start()
        nowPlaying.start()
        NotificationCenter.default.addObserver(forName: .notchNote, object: nil, queue: .main) { [weak self] note in
            let text = note.userInfo?["text"] as? String ?? ""
            let symbol = note.userInfo?["symbol"] as? String ?? "checkmark"
            let detail = note.userInfo?["detail"] as? String
            MainActor.assumeIsolated {
                self?.notchController?.showPeek(NotchActivity(symbol: symbol, text: text, tint: .info, wide: true, detail: detail, kind: .other),
                                                for: detail == nil ? 2 : 4)
            }
        }
        clipboard.onLinkCleaned = { [weak self] in
            self?.notchController?.showPeek(NotchActivity(symbol: "link", text: "Cleaned", tint: .info, wide: true, kind: .other), for: 1.4)
        }
        clipboard.start()
        startScreenshots()
        startEscapeKey()
        calendar.refresh()
        calendar.startAlerts()
        eyeBreak.start()
        audio.start()
        bluetooth.start()
        snapper.updateHotKeys()
        updateClipboardHotKey()
        HotKeyCenter.shared.register(id: Self.searchKeyID, keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey))
        shake.onShake = { [weak self] in
            // A small square beside the pointer, or the whole shelf up in the notch.
            if Prefs.shakeSquare {
                self?.dropSquare.show()
            } else {
                self?.notchController?.show(tab: .shelf, holdFor: 6)
            }
        }
        shake.update()
        snapper.onSnap = { [weak self] layout in
            self?.notchController?.showPeek(NotchActivity(symbol: "rectangle.split.2x1.fill", text: layout.title, tint: .white, wide: true, kind: .windows), for: 1.2)
        }
        snapZones.onPick = { [weak self] layout in self?.snapper.snap(layout) }
        snapZones.isShown = { [weak self] screen in
            guard let self, let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return self.notchController?.screenID == id || self.mirrors.contains { $0.screenID == id }
        }
        circleSearch.updateHotKey()
        updateWatchers()
        // Allowing Accessibility in System Settings turns on what was waiting for it, without a restart.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            // The new answer isn't readable until a moment after the news.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                MainActor.assumeIsolated { self?.updateWatchers() }
            }
        }

        // Settings changed in the Settings window or the welcome tour take effect right away.
        NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged), name: UserDefaults.didChangeNotification, object: nil)

        if !Prefs.onboardingDone {
            showOnboarding()
        }
    }

    /// Features that watch something on the Mac: each starts or stops to match its setting and permission.
    private func updateWatchers() {
        SystemHUD.shared.update()
        DownloadWatcher.shared.update()
        SystemSignals.shared.update()
        snapZones.update()
        lockScreenPlayer.update()
        QuitGuard.shared.update()
        SnippetService.shared.update()
        TypeAheadService.shared.update()
    }

    private var escapeMonitors: [Any] = []

    /// Escape stops Buddy talking (or working on an answer), otherwise closes the open notch.
    /// In other apps it's only watched, never taken away from them; seeing it there needs Accessibility.
    private func startEscapeKey() {
        guard escapeMonitors.isEmpty, !SnapshotMode.isActive else { return }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape) else { return }
            Task { @MainActor in _ = self?.handleEscape(inNotch: false) }
        }) { escapeMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == UInt16(kVK_Escape), let self else { return event }
            let handled = MainActor.assumeIsolated { () -> Bool in
                let inNotch = event.window != nil && event.window === self.notchController?.panelWindow
                // The clipboard window and Settings handle Escape themselves.
                guard inNotch || self.buddy.canBeStopped else { return false }
                // Typing in a field in the notch: the first Escape cancels the edit or clears the search
                // and leaves the field; the next one closes the notch.
                if inNotch, !self.buddy.canBeStopped, let window = event.window, window.firstResponder is NSTextView {
                    NotificationCenter.default.post(name: .notchFieldEscape, object: nil)
                    window.makeFirstResponder(nil)
                    return true
                }
                return self.handleEscape(inNotch: inNotch)
            }
            return handled ? nil : event
        }) { escapeMonitors.append(local) }
        // Watching keys in other apps needs a permission GoldenNotch may not have, so while Buddy is
        // talking or the notch is open, Escape is also claimed as a shortcut, which needs none.
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateEscapeHotKey() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        escapeTimer = timer
    }

    private static let escapeKeyID: UInt32 = 8
    private var escapeRegistered = false
    private var escapeTimer: Timer?

    /// Escape belongs to GoldenNotch only while there's something for it to stop or close.
    private func updateEscapeHotKey() {
        var wanted = buddy.canBeStopped
        if let controller = notchController, controller.model.isExpanded {
            wanted = wanted || !controller.model.isPinned || controller.panelWindow?.isKeyWindow == true
        }
        // The clipboard window handles Escape itself.
        if clipboardPanel.isShown { wanted = false }
        guard wanted != escapeRegistered else { return }
        if wanted {
            escapeRegistered = HotKeyCenter.shared.register(id: Self.escapeKeyID, keyCode: UInt32(kVK_Escape), modifiers: 0)
            if !escapeRegistered { Log.warn("hotkey", "Couldn't claim Escape to stop Buddy") }
        } else {
            HotKeyCenter.shared.unregister(id: Self.escapeKeyID)
            escapeRegistered = false
        }
    }

    private func escapeHotKeyPressed() {
        let panel = notchController?.panelWindow
        let inNotch = panel?.isKeyWindow == true
        if inNotch, !buddy.canBeStopped, let window = panel, window.firstResponder is NSTextView {
            NotificationCenter.default.post(name: .notchFieldEscape, object: nil)
            window.makeFirstResponder(nil)
            return
        }
        _ = handleEscape(inNotch: inNotch)
        updateEscapeHotKey()
    }

    private func handleEscape(inNotch: Bool) -> Bool {
        if buddy.canBeStopped {
            Log.info("buddy", "Escape: stopped")
            buddy.stopForEscape()
            return true
        }
        return notchController?.closeForEscape(unpin: inNotch) ?? false
    }

    /// Watches the screenshot folder while the Screenshots tab is shown, and pops up each new one.
    private func startScreenshots() {
        guard Prefs.visibleTabs.contains(.screenshots), !SnapshotMode.isActive else { return }
        let store = ScreenshotStore.shared
        store.onNewShot = { [weak self] shot in
            guard let controller = self?.notchController else { return }
            if !controller.model.isExpanded { controller.model.tab = .screenshots }
            controller.showPeek(NotchActivity(
                symbol: "camera.viewfinder", text: "Saved", tint: .info, wide: true,
                detail: "Screenshot saved", subtitle: "Hover to see it", kind: .screenshots
            ), for: 3)
        }
        store.start()
    }

    @objc private func defaultsChanged() {
        // May arrive on any thread; coalesce and apply on the main thread.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(self.applySettings), object: nil)
            self.perform(#selector(self.applySettings), with: nil, afterDelay: 0.2)
        }
    }

    @objc private func applySettings() {
        // Re-apply cheap settings; each call does nothing if the state already matches.
        snapper.updateHotKeys()
        circleSearch.updateHotKey()
        buddy.updateHotKey()
        alwaysOnItem?.state = Prefs.buddyAlwaysOn ? .on : .off
        updateClipboardHotKey()
        shake.update()
        if Prefs.bluetoothEnabled { bluetooth.start() } else { bluetooth.stop() }
        devices.update(connectedCount: Prefs.deviceBatteries ? bluetooth.devices.filter(\.isConnected).count : 0)
        agents.update()
        privacy.update()
        updateWatchers()
        updates.applySettings()
        meeting.update(events: calendar.events)
        notchController?.settingsChanged()
        mirrors.forEach { $0.settingsChanged() }
        updateMirrors()
    }

    // MARK: Coding agents

    private static let allowKeyID: UInt32 = 5
    private static let denyKeyID: UInt32 = 6
    private static let clipboardKeyID: UInt32 = 7
    /// Control-Option-K opens Search from anywhere.
    private static let searchKeyID: UInt32 = 9
    private var clipboardKey: HotKeySpec?
    /// Your own shortcut for Take Screenshot (Settings, Screenshots).
    private static let screenshotKeyID: UInt32 = 10
    private var screenshotKey: HotKeySpec?

    /// The clipboard history shortcut, set in Settings; only while clipboard history is on.
    /// True while a new clipboard shortcut is being recorded, so the old one doesn't fire.
    private var recordingHotKey = false

    private func updateClipboardHotKey() {
        let wanted = Prefs.clipboardEnabled && !recordingHotKey ? Prefs.clipboardHotKey : nil
        guard wanted != clipboardKey else { return }
        HotKeyCenter.shared.unregister(id: Self.clipboardKeyID)
        clipboardKey = wanted
        if let wanted { HotKeyCenter.shared.register(id: Self.clipboardKeyID, keyCode: wanted.keyCode, modifiers: wanted.modifiers) }
        updateScreenshotHotKey()
        updatePlainPasteHotKey()
        SnippetService.shared.update()
        QuitGuard.shared.update()
        TypeAheadService.shared.update()
        updateGraphCalcHotKey()
    }

    private static let plainPasteKeyID: UInt32 = 12
    private var plainPasteKey: HotKeySpec?

    private static let graphCalcKeyID: UInt32 = 13
    private var graphCalcKey: HotKeySpec?

    private func updateGraphCalcHotKey() {
        let wanted = recordingHotKey ? nil : Prefs.graphCalcHotKey
        guard wanted != graphCalcKey else { return }
        HotKeyCenter.shared.unregister(id: Self.graphCalcKeyID)
        graphCalcKey = wanted
        if let wanted, !HotKeyCenter.shared.register(id: Self.graphCalcKeyID, keyCode: wanted.keyCode, modifiers: wanted.modifiers) {
            Log.warn("hotkey", "The calculator shortcut \(wanted.title) is taken by another app")
        }
    }

    private func updatePlainPasteHotKey() {
        let wanted = recordingHotKey ? nil : Prefs.plainPasteHotKey
        guard wanted != plainPasteKey else { return }
        HotKeyCenter.shared.unregister(id: Self.plainPasteKeyID)
        plainPasteKey = wanted
        if let wanted { HotKeyCenter.shared.register(id: Self.plainPasteKeyID, keyCode: wanted.keyCode, modifiers: wanted.modifiers) }
    }

    private static let projectionKeyID: UInt32 = 11
    private var projectionKey: HotKeySpec?

    /// The Extend / Mirror picker's shortcut exists only while a second display is connected,
    /// so on the laptop alone the keys still belong to whatever app is in front.
    private func updateProjectionHotKey() {
        let wanted = recordingHotKey || !QuickTools.hasSecondDisplay ? nil : Prefs.projectionHotKey
        guard wanted != projectionKey else { return }
        HotKeyCenter.shared.unregister(id: Self.projectionKeyID)
        projectionKey = wanted
        if let wanted, !HotKeyCenter.shared.register(id: Self.projectionKeyID, keyCode: wanted.keyCode, modifiers: wanted.modifiers) {
            Log.warn("hotkey", "The display picker shortcut \(wanted.title) is taken by another app")
        }
    }

    private func updateScreenshotHotKey() {
        updateProjectionHotKey()
        let wanted = recordingHotKey ? nil : Prefs.screenshotHotKey
        guard wanted != screenshotKey else { return }
        HotKeyCenter.shared.unregister(id: Self.screenshotKeyID)
        screenshotKey = wanted
        if let wanted, !HotKeyCenter.shared.register(id: Self.screenshotKeyID, keyCode: wanted.keyCode, modifiers: wanted.modifiers) {
            Log.warn("hotkey", "The screenshot shortcut \(wanted.title) is taken by another app")
        }
    }

    private func agentsChanged() {
        let waiting = !agents.requests.isEmpty
        notchController?.followPointer = waiting && Prefs.agentsFollowPointer
        // Control-Option-Command-Y and -N answer the first request, and exist only while one waits.
        if waiting {
            let mods = UInt32(controlKey | optionKey | cmdKey)
            let allow = HotKeyCenter.shared.register(id: Self.allowKeyID, keyCode: UInt32(kVK_ANSI_Y), modifiers: mods)
            let deny = HotKeyCenter.shared.register(id: Self.denyKeyID, keyCode: UInt32(kVK_ANSI_N), modifiers: mods)
            if agents.answerKeysWork != (allow && deny) { agents.answerKeysWork = allow && deny }
        } else {
            HotKeyCenter.shared.unregister(id: Self.allowKeyID)
            HotKeyCenter.shared.unregister(id: Self.denyKeyID)
        }
        notchController?.recomputeActivity()
    }

    @objc private func hotKeyPressed(_ note: Notification) {
        guard let id = note.userInfo?["id"] as? UInt32 else { return }
        if id == Self.escapeKeyID {
            escapeHotKeyPressed()
            return
        }
        if id == Self.searchKeyID {
            notchController?.showSearch()
            return
        }
        if id == Self.graphCalcKeyID {
            GraphCalcController.shared.toggle()
            return
        }
        if id == Self.plainPasteKeyID {
            // A moment for the shortcut's own keys to come up, so they don't mix into the paste.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { QuickToggles.pastePlain() }
            return
        }
        if id == Self.projectionKeyID {
            ProjectionPicker.shared.toggle()
            return
        }
        if id == Self.screenshotKeyID {
            ScreenshotTaker.take(.area)
            return
        }
        if id == Self.clipboardKeyID {
            if Prefs.clipboardInNotch {
                notchController?.showClipboard()
            } else {
                clipboardPanel.toggle()
            }
            return
        }
        guard id == Self.allowKeyID || id == Self.denyKeyID, let request = agents.requests.first else { return }
        // Allow from the keyboard only when you could see the whole command: in the open panel,
        // or in the closed notch when it's one short command. Otherwise the shortcut opens the panel.
        let review = AgentCenter.review(request.detail.isEmpty ? request.tool : request.detail)
        // A request that only just came up may not be the one you meant to answer.
        guard agents.canBeAnswered else { return }
        if id == Self.allowKeyID {
            // The shortcut only approves what fits on one line in front of you. Anything longer opens
            // the panel, where Allow Once unlocks after you've scrolled through all of it.
            guard review.shown, notchController?.isAsking(review.first) == true else {
                notchController?.show(tab: .agents, holdFor: Prefs.agentsTimeout)
                return
            }
        }
        let allow = id == Self.allowKeyID
        agents.decide(request, allow ? .allow : .deny)
        notchController?.showPeek(NotchActivity(symbol: allow ? "checkmark.circle.fill" : "xmark.circle.fill", text: allow ? "Allowed" : "Denied", tint: allow ? .good : .info, wide: true, kind: .agents), for: 1.5)
    }

    private func agentActivity(_ urgency: NotchWindowController.AgentUrgency) -> NotchActivity? {
        guard Prefs.agentsEnabled else { return nil }
        switch urgency {
        case .urgent:
            if let request = agents.requests.first {
                let review = AgentCenter.review(request.detail.isEmpty ? request.tool : request.detail)
                let hint = review.shown ? "⌃⌥⌘Y Allow   ⌃⌥⌘N Deny" : "⌃⌥⌘Y Show all   ⌃⌥⌘N Deny"
                return NotchActivity(symbol: ClaudeMark.symbolName, text: "Allow?", tint: .gold, wide: true, detail: agents.label(for: request), subtitle: AgentCenter.verb(for: request.tool), kind: .agents, deadline: request.receivedAt.addingTimeInterval(Prefs.agentsTimeout), code: review.first, codeMore: review.more, keyHint: agents.answerKeysWork ? hint : nil)
            }
            let waiting = agents.sessions.filter { $0.state == .waiting }
            guard !waiting.isEmpty else { return nil }
            return NotchActivity(symbol: ClaudeMark.symbolName, text: waiting.count == 1 ? "Needs you" : "\(waiting.count) need you", tint: .gold, wide: true, kind: .agents)
        case .ongoing:
            let working = agents.sessions.filter { $0.state == .working }.count
            guard working > 0 else { return nil }
            // Your Claude usage stays on the right while Claude Code works, if it's turned on.
            let usage = ClaudeUsage.shared
            if Prefs.activityAllowed(.claude), let text = usage.notchText {
                return NotchActivity(symbol: "terminal.fill", text: working > 1 ? "\(working) · " + text : text,
                                     tint: NotchWindowController.claudeTint(usage.topLimit), wide: text.contains("·"),
                                     kind: .agents, quietNumbers: true)
            }
            return NotchActivity(symbol: "terminal.fill", text: "\(working)", tint: .info, kind: .agents)
        }
    }

    // MARK: Other displays

    private var servicesForMirrors: NotchServices?

    @objc private func screensChanged() {
        updateProjectionHotKey()
        mirrors.forEach { $0.stop() }
        mirrors.removeAll()
        updateMirrors()
    }

    /// "Show on: All displays" puts a copy on each extra display.
    private func updateMirrors() {
        guard let services = servicesForMirrors, let main = notchController else { return }
        guard Prefs.showOn == .all else {
            mirrors.forEach { $0.stop() }
            mirrors.removeAll()
            return
        }
        let mainID = main.screenID
        let wanted = NSScreen.screens.filter {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) != mainID
        }
        let wantedIDs = Set(wanted.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID })
        mirrors.removeAll { mirror in
            guard let id = mirror.screenID, wantedIDs.contains(id) else {
                mirror.stop()
                return true
            }
            return false
        }
        let have = Set(mirrors.compactMap(\.screenID))
        for screen in wanted {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID, !have.contains(id) else { continue }
            let mirror = NotchWindowController(services: services, screen: screen)
            mirror.onOpenSettings = { [weak self] in self?.openSettings() }
            mirror.startMirror(of: main)
            mirrors.append(mirror)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        ListeningQuiet.restore()
        Log.stop()
        caffeinate.stop()
        // Any request still waiting goes back to Claude Code's own prompt.
        agents.requests.forEach { agents.askInTerminal($0) }
    }

    @objc private func takeScreenshot() { ScreenshotTaker.take(.area) }

    @objc private func openSearch() { notchController?.showSearch() }

    /// Puts the app's log and macOS's crash reports for it in a folder on the Desktop.
    @objc private func exportDiagnostics() {
        Log.info("log", "Diagnostics exported")
        Log.exportDiagnostics()
    }

    /// Files opened with GoldenNotch (for example `open -a "GoldenNotch" file.pdf`) go on the shelf.
    func application(_ sender: NSApplication, open urls: [URL]) {
        shelf.add(urls: urls)
    }

    // MARK: Menu bar item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "GoldenNotch")

        let menu = NSMenu()
        menu.autoenablesItems = false
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let versionItem = NSMenuItem(title: version.isEmpty ? "GoldenNotch" : "GoldenNotch \(version)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        menu.addItem(.separator())

        let pin = addItem(to: menu, title: "Keep Panel Open", action: #selector(togglePinned), key: "")
        pinItem = pin
        addItem(to: menu, title: "Search…  ⌃⌥K", action: #selector(openSearch), key: "")
        addItem(to: menu, title: "Take Screenshot", action: #selector(takeScreenshot), key: "")
        addItem(to: menu, title: "Add Files to Shelf…", action: #selector(addFiles), key: "")
        addItem(to: menu, title: "Paste to Shelf", action: #selector(pasteToShelf), key: "")
        addItem(to: menu, title: "Clear Shelf", action: #selector(clearShelf), key: "")
        menu.addItem(.separator())
        addItem(to: menu, title: "Ask Buddy…", action: #selector(openBuddy), key: "")
        addItem(to: menu, title: "Talk to Buddy Hands-Free", action: #selector(toggleHandsFree), key: "")
        alwaysOnItem = addItem(to: menu, title: "Always Listen for “Buddy”", action: #selector(toggleAlwaysOn), key: "")
        alwaysOnItem?.state = Prefs.buddyAlwaysOn ? .on : .off
        addItem(to: menu, title: "Circle to Search", action: #selector(startCircleSearch), key: "")
        addItem(to: menu, title: "Start 25-Minute Timer", action: #selector(startFocusTimer), key: "")
        addItem(to: menu, title: "Teleprompter from Notes", action: #selector(prompterFromNotes), key: "")
        addItem(to: menu, title: "Teleprompter from Clipboard", action: #selector(prompterFromClipboard), key: "")
        addItem(to: menu, title: "Keep Mac Awake", action: #selector(toggleCaffeinate), key: "")
        addItem(to: menu, title: "Refresh Weather", action: #selector(refreshWeather), key: "")
        menu.addItem(.separator())
        addItem(to: menu, title: "Settings…", action: #selector(openSettingsFromMenu), key: ",")
        addItem(to: menu, title: "Welcome Tour…", action: #selector(showOnboarding), key: "")
        addItem(to: menu, title: "Export Diagnostics…", action: #selector(exportDiagnostics), key: "")
        menu.addItem(.separator())
        // Shown once an update has downloaded; otherwise it installs by itself when you quit.
        let update = addItem(to: menu, title: "Restart to Update", action: #selector(restartToUpdate), key: "")
        update.isHidden = true
        updateItem = update
        updateWatch = updates.$readyVersion
            .receive(on: RunLoop.main)
            .sink { [weak self] version in
                self?.updateItem?.isHidden = version == nil
                self?.updateItem?.title = version.map { "Restart to Update to \($0)" } ?? "Restart to Update"
            }
        menu.addItem(NSMenuItem(title: "Quit GoldenNotch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        item.menu = menu
        statusItem = item
    }

    @objc private func restartToUpdate() {
        updates.restartToUpdate()
    }

    @discardableResult
    private func addItem(to menu: NSMenu, title: String, action: Selector, key: String) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.target = self
        menu.addItem(menuItem)
        return menuItem
    }

    @objc private func togglePinned() {
        guard let controller = notchController else { return }
        controller.setPinned(!controller.isPinned)
        pinItem?.state = controller.isPinned ? .on : .off
    }

    @objc private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "Add to Shelf"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            shelf.add(urls: panel.urls)
        }
    }

    @objc private func pasteToShelf() {
        if shelf.paste() { notchController?.show(tab: .shelf, holdFor: 3) }
    }

    @objc private func clearShelf() {
        shelf.removeAll()
    }

    @objc private func openBuddy() {
        notchController?.show(tab: .buddy, holdFor: 10)
    }

    @objc private func toggleHandsFree() {
        guard Prefs.buddyEnabled else { return openBuddy() }
        buddy.toggleHandsFree()
    }

    @objc private func toggleAlwaysOn() {
        guard Prefs.buddyEnabled else { return openBuddy() }
        buddy.setAlwaysOn(!Prefs.buddyAlwaysOn)
    }

    /// What Buddy does by itself when you say "next song" or "turn it down".
    private func connectBuddy() {
        buddy.onMedia = { [weak self] action in
            guard let self else { return }
            switch action {
            case .play: if self.nowPlaying.track?.isPlaying != true { self.nowPlaying.send(.playPause) }
            case .pause: if self.nowPlaying.track?.isPlaying == true { self.nowPlaying.send(.playPause) }
            case .next: self.nowPlaying.send(.next)
            case .previous: self.nowPlaying.send(.previous)
            }
        }
        buddy.onVolume = { [weak self] change in
            guard let audio = self?.audio else { return }
            switch change {
            case .up, .down:
                // Two steps of the keys, so it's worth saying.
                let step = { MediaKey.step(from: $0, up: change == .up, fine: false) }
                audio.setVolume(step(step(audio.volume)))
            case .mute: audio.setMuted(true)
            case .unmute: audio.setMuted(false)
            }
        }
    }

    @objc private func startCircleSearch() {
        circleSearch.begin()
    }

    @objc private func toggleCaffeinate(_ sender: NSMenuItem) {
        caffeinate.toggle()
        sender.state = caffeinate.isActive ? .on : .off
    }

    @objc private func startFocusTimer() {
        timer.start(minutes: 25)
    }

    @objc private func prompterFromNotes() {
        prompter.start(with: notes.text)
    }

    @objc private func prompterFromClipboard() {
        prompter.start(with: NSPasteboard.general.string(forType: .string) ?? "")
    }

    @objc private func refreshWeather() {
        weather.refresh()
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    // MARK: Onboarding

    @objc func showOnboarding() {
        if onboardingWindow == nil {
            let view = OnboardingView(
                weather: weather,
                calendar: calendar,
                buddy: buddy,
                bluetooth: bluetooth,
                onFinish: { [weak self] in self?.finishOnboarding() }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            onboardingWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    private func finishOnboarding() {
        Prefs.onboardingDone = true
        onboardingWindow?.close()
        onboardingWindow = nil
        // Show off the notch once so it's obvious where everything lives.
        notchController?.show(tab: .home, holdFor: 4)
    }

    // MARK: Settings window

    func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(
                weather: weather,
                calendar: calendar,
                buddy: buddy,
                bluetooth: bluetooth,
                dataFolder: shelf.dataFolder,
                onShelfRetentionChange: { [weak self] in self?.shelf.refresh() },
                agents: agents,
                updates: updates
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "GoldenNotch Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
