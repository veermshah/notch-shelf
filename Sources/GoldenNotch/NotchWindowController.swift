import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

// MARK: Shared state

enum NotchTab: String, CaseIterable, Identifiable {
    case home
    case search
    // The shelf and screenshots sit right beside Home: they are what gets used most.
    case shelf
    case screenshots
    case music
    case calendar
    case notes
    case todos
    case clipboard
    case timer
    case controls
    case system
    case mirror
    case buddy
    /// Claude and OpenAI plan limits and the week's use.
    case usage
    // Last, so turning it on adds an icon at the end instead of shifting the others.
    case agents

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .search: return "magnifyingglass"
        case .music: return "music.note"
        case .shelf: return "tray.full"
        case .screenshots: return "camera.viewfinder"
        case .calendar: return "calendar"
        case .notes: return "square.and.pencil"
        case .todos: return "checklist"
        case .clipboard: return "clipboard"
        case .timer: return "timer"
        case .controls: return "slider.horizontal.3"
        case .system: return "cpu"
        case .agents: return "chevron.left.forwardslash.chevron.right"
        case .mirror: return "web.camera"
        case .buddy: return "sparkles"
        case .usage: return "chart.bar.xaxis"
        }
    }

    /// One word under the icon in the tab row.
    var shortTitle: String {
        switch self {
        case .home: return "Home"
        case .search: return "Search"
        case .music: return "Music"
        case .shelf: return "Shelf"
        case .screenshots: return "Shots"
        case .calendar: return "Calendar"
        case .notes: return "Notes"
        case .todos: return "To-do"
        case .clipboard: return "Clipboard"
        case .timer: return "Timer"
        case .controls: return "Controls"
        case .system: return "System"
        case .agents: return "Claude"
        case .mirror: return "Mirror"
        case .buddy: return "Buddy"
        case .usage: return "Usage"
        }
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Search"
        case .music: return "Music"
        case .shelf: return "File shelf"
        case .screenshots: return "Recent screenshots"
        case .calendar: return "Calendar"
        case .notes: return "Notes"
        case .todos: return "To-do list"
        case .clipboard: return "Clipboard history"
        case .timer: return "Timer and eye breaks"
        case .controls: return "Controls"
        case .system: return "System monitor"
        case .agents: return "Claude Code"
        case .mirror: return "Camera check"
        case .buddy: return "Buddy (Claude)"
        case .usage: return "Claude and OpenAI usage"
        }
    }
}

enum ActivityTint: Equatable {
    case white, green, red, orange, purple, blue, cyan, yellow, accent
    /// Claude or Buddy has something for you: a question, or its light. The gold of the icon.
    case gold

    // One job per color, so the closed notch reads at a glance.
    /// Needs you now: a permission request, time's up, low battery, an event starting.
    static let needsYou = ActivityTint.red
    /// Something is listening or watching: mic, camera, Buddy hearing or seeing.
    static let privacy = ActivityTint.orange
    /// Good news: charging, finished, allowed.
    static let good = ActivityTint.green
    /// Just information: a running timer, volume, window snaps.
    static let info = ActivityTint.white

    /// `.accent` follows the album art's color; it falls back to green.
    func color(accent: NSColor? = nil) -> Color {
        switch self {
        case .white: return .white
        case .green: return Color(red: 0.30, green: 0.85, blue: 0.45)
        case .red: return Color(red: 1.0, green: 0.33, blue: 0.33)
        case .orange: return Color(red: 1.0, green: 0.62, blue: 0.22)
        case .purple: return Color(red: 0.70, green: 0.50, blue: 1.0)
        case .blue: return Color(red: 0.35, green: 0.62, blue: 1.0)
        case .cyan: return Color(red: 0.35, green: 0.85, blue: 0.95)
        case .yellow: return Color(red: 1.0, green: 0.84, blue: 0.30)
        case .gold: return Theme.gold
        case .accent: return accent.map { Color(nsColor: $0) } ?? Color(red: 0.30, green: 0.85, blue: 0.45)
        }
    }
}

/// What the collapsed notch shows beside the camera housing.
struct NotchActivity: Equatable {
    var symbol: String
    var text: String = ""
    var tint: ActivityTint = .white
    var wide = false
    var showsBars = false
    /// Shows the album art on the left instead of the symbol.
    var showsArtwork = false
    /// A 0 to 1 meter on the right instead of text (volume).
    var level: Double?
    /// A line that drops down below the notch, like a notification banner.
    var detail: String?
    /// Quieter text after the banner line, like the artist after a song title.
    var subtitle: String?
    /// What it's about, so it can be turned off in Settings.
    var kind: ActivityKind = .other
    /// When an answer is due (a Claude Code request): the closed notch shows a ring that drains until then.
    var deadline: Date? = nil
    /// The exact command or path a Claude Code request is about, shown under the banner.
    var code: String? = nil
    /// What's left of the command when it isn't all shown ("+ 1 more command").
    var codeMore: String? = nil
    /// The keys that answer it, on their own row ("⌃⌥⌘Y Allow   ⌃⌥⌘N Deny").
    var keyHint: String? = nil
    /// Draw the right-hand text as Claude usage: small, gray numbers.
    var quietNumbers = false
}

/// Shared state between the window controller and the SwiftUI views.
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    @Published var isDropTargeted = false
    @Published var isPinned = false
    @Published var isTyping = false
    @Published var isHovering = false
    @Published var hasNotch = true
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var topInset: CGFloat = 32
    @Published var tab: NotchTab = .home
    /// Opens the panel (a click on the closed notch).
    var requestExpand: (() -> Void)?
    /// A section says how tall it needs to be.
    var fit: ((NotchTab, CGFloat) -> Void)?
    /// Closes the panel (after pasting from the clipboard).
    var requestCollapse: (() -> Void)?
    /// Bumped when the clipboard shortcut opens the panel, so the search field takes focus.
    @Published var clipboardFocusRequest = 0
    /// Bumped by the Search shortcut, so the field takes the keyboard.
    @Published var searchFocusRequest = 0
    /// The shelf shows Recently Removed instead of the files.
    @Published var shelfShowsRecent = false
    /// The grid of every section is showing in place of the open one.
    @Published var showingSections = false

    /// The sections you can move between, in your order. Search has its own button.
    var pages: [NotchTab] { tabs.filter { $0 != .search } }

    /// Moves to the next (1) or previous (-1) section, looping around at the ends.
    func step(_ direction: Int) {
        let pages = self.pages
        guard let index = pages.firstIndex(of: tab) else {
            if let first = pages.first { tab = first }
            return
        }
        let next = Self.steppedIndex(from: index, by: direction, count: pages.count)
        if next != index { tab = pages[next] }
    }

    /// An answer you hear, or see beside the pointer, leaves the notch closed.
    static func answerStaysQuiet(speaks: Bool, beside: Bool) -> Bool { speaks || beside }

    static func steppedIndex(from index: Int, by direction: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        // Past the last section comes the first again, and the other way round.
        return ((index + (direction > 0 ? 1 : (direction < 0 ? -1 : 0))) % count + count) % count
    }
    @Published var activity: NotchActivity?
    /// The tabs shown in the top bar, in order (Settings, Layout).
    @Published var tabs: [NotchTab] = Prefs.visibleTabs
    /// Width of the open panel (Compact, Standard or Wide).
    @Published var panelWidth: CGFloat = Prefs.panelWidth.points
    /// Some app is using the microphone or the camera (the small dot beside the notch).
    @Published var micInUse = false
    /// Buddy is talking and there is light behind the notch.
    @Published var isGlowing = false
    @Published var cameraInUse = false
    /// Full screen with "activities only": the notch stays closed.
    @Published var expandSuppressed = false

    static let contentHeight: CGFloat = 184
    /// The sections that have enough to show right now to deserve a taller panel.
    @Published var roomyTabs: Set<NotchTab> = []
    /// How tall those really need to be, so a short question doesn't come in a big empty panel.
    @Published var fitted: [NotchTab: CGFloat] = [:]
    /// A little air between the top bar and the open section.
    static let contentTopGap: CGFloat = 6
    /// Above and below what a section shows, inside its height.
    static let contentMargins: CGFloat = 22
    static let expandedWidth: CGFloat = 800
    /// Room around the open panel for its shadow.
    static let shadowPad: CGFloat = 26
    /// The little outward curves where the panel meets the top edge of the screen.
    var earRadius: CGFloat { isExpanded ? 14 : (hasNotch ? 6 : 4) }
    /// The closed shape on a display without a notch: a pill, or a small card once it has more to say.
    var pillRadius: CGFloat { min(collapsedSize.height / 2, 18) }
    var bottomRadius: CGFloat { isExpanded ? 30 : (activity?.detail != nil ? 18 : (hasNotch ? 11 : 7)) }

    var collapsedSize: CGSize { collapsedSize(for: activity) }

    func collapsedSize(for activity: NotchActivity?) -> CGSize {
        let ears: CGFloat = (hasNotch ? 6 : 4) * 2
        guard let activity else {
            return CGSize(width: notchSize.width + ears, height: notchSize.height)
        }
        // The command in its box, the keys under it, and room below.
        let codeRows: CGFloat = activity.code != nil ? 34 + (activity.keyHint != nil ? 24 : 0) + 8 : 0
        let bannerHeight: CGFloat = (activity.detail != nil ? 30 : 0) + codeRows
        if hasNotch {
            let side: CGFloat = activity.code != nil ? 110 : 82
            return CGSize(width: notchSize.width + side * 2 + ears, height: notchSize.height + bannerHeight)
        }
        let width: CGFloat = activity.code != nil ? 420 : (activity.detail != nil ? 320 : (activity.wide ? 240 : 150))
        // Without a notch, a banner gets one row of its own instead of wings around a camera.
        if activity.detail != nil { return CGSize(width: width + ears, height: 30 + codeRows) }
        return CGSize(width: width + ears, height: 24)
    }

    var collapsedSideWidth: CGFloat {
        let ears: CGFloat = (hasNotch ? 6 : 4) * 2
        let inner = collapsedSize.width - ears
        return hasNotch ? (inner - notchSize.width) / 2 : inner / 2
    }

    var expandedSize: CGSize { expandedSize(for: tab) }

    func expandedSize(for tab: NotchTab) -> CGSize {
        CGSize(width: max(panelWidth, notchSize.width + 500),
               height: topInset + Self.contentTopGap + Self.contentHeight(for: tab, roomy: roomyTabs, fitted: fitted))
    }

    /// Sections with more to read than fits the usual panel get a taller one, and only while they
    /// need it: Buddy once there is a conversation, Agents while Claude is waiting on an answer.
    static func contentHeight(for tab: NotchTab, roomy: Set<NotchTab>, fitted: [NotchTab: CGFloat] = [:]) -> CGFloat {
        // Usage always has two rings, a chart and totals to fit.
        if tab == .usage { return 268 }
        guard roomy.contains(tab) else { return contentHeight }
        if let height = fitted[tab] { return min(max(height, contentHeight), 320) }
        switch tab {
        case .buddy: return 320
        case .agents: return 290
        case .music: return 262
        default: return contentHeight
        }
    }
}

/// Every service the notch shows, passed to the views in one bundle.
struct NotchServices {
    let shelf: ShelfStore
    let battery: BatteryMonitor
    let weather: WeatherService
    let nowPlaying: NowPlayingService
    let calendar: CalendarService
    let clipboard: ClipboardHistory
    let timer: TimerService
    let buddy: BuddyController
    let caffeinate: CaffeinateService
    let eyeBreak: EyeBreakService
    let notes: NotesStore
    let audio: AudioService
    let bluetooth: BluetoothService
    let shortcuts: ShortcutsService
    let agents: AgentCenter
    let meeting: MeetingService
    let devices: DeviceBatteryService
    let prompter: TeleprompterController
    /// Search: apps, files, commands and sums.
    let launcher = Launcher()
    /// Processor, memory and network readings for the System tab.
    let system = SystemStats()
    /// A volume slider for each app that is playing sound.
    let appVolumes = AppVolumes()
}

// MARK: Window controller

/// Owns the notch panel: places it, expands it on hover, file drag or shortcut,
/// shows live activities while collapsed, and collapses when the pointer leaves.
@MainActor
final class NotchWindowController: NSObject {
    var onOpenSettings: (() -> Void)?

    let model = NotchViewModel()
    private let services: NotchServices

    private var panel: NotchPanel?
    private let shelfKeys = ShelfKeys()
    private var screen: NSScreen?
    private var pollTimer: Timer?
    private var outsideSince: Date?
    /// After Escape closes the notch, it stays closed until the pointer leaves it.
    private var waitForLeave = false
    private var insideSince: Date?
    private var holdOpenUntil: Date?
    private var peek: NotchActivity?
    private var lastBattery: BatteryMonitor.State?
    private var lastShelfCount: Int
    private var cancellables = Set<AnyCancellable>()

    static let toggleHotKeyID: UInt32 = 2

    enum AgentUrgency { case urgent, ongoing }
    /// Coding agents' activity: `.urgent` for a session waiting on you, `.ongoing` for one that's working.
    var agentActivity: ((AgentUrgency) -> NotchActivity?)?
    /// The meeting countdown, when a call starts soon.
    var meetingActivity: (() -> NotchActivity?)?

    var isPinned: Bool { model.isPinned }

    /// While a Claude Code request waits, the notch moves to the display with the pointer (Settings, Displays).
    var followPointer = false {
        didSet {
            guard followPointer != oldValue else { return }
            if model.isExpanded { relayoutAfterCollapse = true } else { layout() }
            applyVisibility()
        }
    }
    private var relayoutAfterCollapse = false

    /// Set for the extra copies on other displays ("Show on: All displays"); nil means follow Settings.
    private let fixedScreen: NSScreen?
    private enum Suppression { case none, activitiesOnly, hidden }
    private var suppression: Suppression = .none
    /// Whether the suppression comes from a full screen app (a Claude Code request still shows then).
    private var suppressedByFullScreen = false
    private var lastSuppressionCheck = Date.distantPast
    /// Just plugged in: waiting for macOS's charge estimate to announce the milestones.
    private var pendingChargeNote = false

    var screenID: CGDirectDisplayID? {
        screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    init(services: NotchServices, screen: NSScreen? = nil) {
        self.services = services
        fixedScreen = screen
        lastShelfCount = services.shelf.items.count
        super.init()
    }

    // MARK: The light behind the notch

    private let light = NotchGlow()

    private func startGlow() {
        services.buddy.voiceLevel
            .sink { [weak self] level in
                guard let self else { return }
                self.isVoiceLit = level != nil
                // Still waiting for an answer: that light goes on by itself.
                if level != nil || self.askLight == nil { self.glow(level) }
            }
            .store(in: &cancellables)
        services.agents.$requests.map { !$0.isEmpty }
            .combineLatest(services.buddy.$review.map { $0 != nil })
            .map { $0 || $1 }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] asks in self?.lightQuestion(asks) }
            .store(in: &cancellables)
    }

    private var isVoiceLit = false
    private var askLight: Timer?

    /// Claude or Buddy waits for your answer: the light comes and goes slowly until you give it.
    private func lightQuestion(_ asks: Bool) {
        askLight?.invalidate()
        askLight = nil
        guard asks, !SnapshotMode.isActive else {
            if !isVoiceLit { glow(nil) }
            return
        }
        if Motion.reduced, !isVoiceLit { glow(0.4) }
        let start = Date()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isVoiceLit else { return }
                self.glow(Motion.reduced ? 0.4 : Float(0.34 - 0.2 * cos(Date().timeIntervalSince(start) * 2.2)))
            }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        askLight = timer
    }

    private func glow(_ level: Float?) {
        guard let level, Prefs.buddyGlow, let panel, panel.isVisible else {
            light.fade()
            if model.isGlowing { model.isGlowing = false }
            return
        }
        if !model.isGlowing { model.isGlowing = true }
        let shape = NotchGlow.Outline(frame: frame(for: model.isExpanded ? model.expandedSize : model.collapsedSize), ears: model.earRadius,
                                      corners: !model.hasNotch && !model.isExpanded ? model.pillRadius : model.bottomRadius, isPill: !model.hasNotch && !model.isExpanded)
        light.shine(level, around: shape, under: panel)
    }

    func start() {
        startGlow()
        layout()
        observeSystem()
        model.requestExpand = { [weak self] in self?.expand() }
        model.requestCollapse = { [weak self] in self?.collapseForPaste() }
        shelfKeys.start(
            shelf: services.shelf,
            isShelfShowing: { [weak self] in self?.model.isExpanded == true && self?.model.tab == .shelf },
            window: { [weak self] in self?.panel }
        )

        // Recompute the collapsed live activity whenever something it shows changes.
        let changes: [AnyPublisher<Void, Never>] = [
            services.timer.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.nowPlaying.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.buddy.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            DrawingBoard.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.shelf.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.caffeinate.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.eyeBreak.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            ClaudeUsage.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            LyricsService.shared.$currentLine.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            DownloadWatcher.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            SystemSignals.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            Stopwatch.shared.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.recomputeActivity() }
            .store(in: &cancellables)

        services.shelf.$items
            .map { $0.count }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] count in self?.shelfCountChanged(count) }
            .store(in: &cancellables)

        services.battery.$state
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] state in self?.batteryChanged(state) }
            .store(in: &cancellables)

        model.$isDropTargeted
            .removeDuplicates()
            .sink { [weak self] targeted in
                guard let self, targeted else { return }
                // Defer so we never change state in the middle of a SwiftUI update.
                self.perform(#selector(self.expandForDrop), with: nil, afterDelay: 0)
            }
            .store(in: &cancellables)

        model.$isExpanded.combineLatest(model.$tab)
            .receive(on: RunLoop.main)
            .sink { [weak self] expanded, tab in
                guard let self else { return }
                self.services.nowPlaying.setFastPolling(expanded && (tab == .music || tab == .home))
                if expanded && (tab == .home || tab == .calendar) { self.services.calendar.refresh() }
                if expanded && tab == .controls {
                    self.services.shortcuts.loadIfNeeded()
                    self.services.bluetooth.refresh()
                    self.services.audio.refreshDevices()
                }
            }
            .store(in: &cancellables)

        services.nowPlaying.$track
            .map { $0.map { "\($0.title)|\($0.artist)" } }
            .removeDuplicates()
            .dropFirst()
            .debounce(for: .seconds(1.2), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.trackChanged(self.services.nowPlaying.track)
            }
            .store(in: &cancellables)

        services.nowPlaying.$track.combineLatest(services.nowPlaying.$lyrics)
            .receive(on: RunLoop.main)
            .sink { track, embedded in LyricsService.shared.update(track: track, embedded: embedded) }
            .store(in: &cancellables)
        // The words get a taller panel while they are showing.

        services.audio.onVolumeChange = { [weak self] volume, muted in
            guard Prefs.volumeHUD || SystemHUD.shared.isOn else { return }
            self?.showPeek(SystemHUD.activity(for: .volume(volume, muted: muted)), for: 1.6)
        }
        SystemHUD.shared.audio = services.audio
        SystemHUD.shared.onLevel = { [weak self] level in
            self?.showPeek(SystemHUD.activity(for: level), for: 1.6)
        }
        SystemSignals.shared.onChange = { [weak self] activity in
            self?.showPeek(activity, for: activity.detail == nil ? 1.8 : 2.4)
        }
        DownloadWatcher.shared.onFinish = { [weak self] file in
            guard let self else { return }
            if Prefs.downloadsToShelf { self.services.shelf.add(urls: [file]) }
            // After the shelf has said "Added", so this is the one that stays.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.showPeek(NotchActivity(symbol: "checkmark.circle.fill", text: "Done", tint: .good, wide: true, detail: file.lastPathComponent,
                                             subtitle: Prefs.downloadsToShelf ? "On your shelf" : "Downloaded", kind: .downloads), for: 4)
            }
        }
        services.bluetooth.onConnectionChange = { [weak self] device, connected in
            guard let self else { return }
            let devices = self.services.devices
            devices.update(connectedCount: self.services.bluetooth.devices.filter(\.isConnected).count)
            guard Prefs.bluetoothAlerts else { return }
            let show = { [weak self] in
                let battery = connected ? devices.battery(for: device.name) : nil
                let lowest = battery?.lowest
                let low = lowest.map { Double($0) <= Prefs.lowDeviceBattery } ?? false
                self?.showPeek(NotchActivity(
                    symbol: device.symbol,
                    text: lowest.map { "\($0)%" } ?? (connected ? "Connected" : "Disconnected"),
                    tint: low ? .needsYou : .info,
                    wide: true,
                    level: lowest.map { Double($0) / 100 },
                    detail: device.name,
                    subtitle: battery?.compact,
                    kind: battery == nil ? .bluetooth : .devices
                ), for: 3)
            }
            // Read the levels first so the heads-up can show them (a second or so after connecting).
            if connected, Prefs.deviceBatteries { devices.refresh(then: show) } else { show() }
        }
        services.devices.onLow = { [weak self] name, level in
            self?.showPeek(NotchActivity(symbol: "battery.25percent", text: "\(level)%", tint: .red, wide: true, detail: "\(name) battery low", kind: .devices), for: 5)
        }
        services.calendar.onEventStart = { [weak self] event in
            self?.showPeek(NotchActivity(symbol: "calendar", text: "Now", tint: .red, wide: true, detail: event.title, kind: .events), for: 6)
        }
        services.eyeBreak.onBreakStart = { [weak self] in
            if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
            self?.recomputeActivity()
        }
        services.eyeBreak.onBreakEnd = { [weak self] in
            NSSound(named: "Tink")?.play()
            self?.recomputeActivity()
        }

        services.timer.onFinish = { [weak self] in
            let title = self?.services.timer.finishedTitle ?? "Time's up"
            self?.showPeek(NotchActivity(symbol: "bell.fill", text: "Done", tint: .needsYou, wide: true, detail: title, kind: .timer), for: 6)
        }
        followNeeds()
        services.buddy.onShowPanel = { [weak self] in
            self?.show(tab: .buddy, holdFor: 8)
        }
        services.buddy.onAnswered = { [weak self] in
            // A spoken answer, or one shown beside the pointer, doesn't need the notch open too.
            // Opening the notch while Buddy is at it shows the text (see `expand`).
            guard let self, !NotchViewModel.answerStaysQuiet(speaks: Prefs.buddySpeak, beside: Prefs.buddyCompanion) else { return }
            self.show(tab: .buddy, holdFor: 12)
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
        // Control-Option-N opens or closes the panel.
        HotKeyCenter.shared.register(
            id: Self.toggleHotKeyID,
            keyCode: UInt32(kVK_ANSI_N),
            modifiers: UInt32(controlKey | optionKey)
        )

        startPointerPolling()
        startGestures()
        recomputeActivity()
    }

    private let gestures = NotchGestures()

    private func startGestures() {
        gestures.isOverNotch = { [weak self] in
            guard let self, !self.model.isExpanded, !self.model.expandSuppressed else { return false }
            let point = NSEvent.mouseLocation
            // Not the bottom of a display above this one.
            return self.frame(for: self.model.collapsedSize).insetBy(dx: -10, dy: -10).contains(point) && point.y <= (self.screen?.frame.maxY ?? point.y)
        }
        // Resting on the notch opens it; not while fingers are swiping there.
        gestures.onTouch = { [weak self] in self?.insideSince = Date().addingTimeInterval(0.5) }
        gestures.onSwipe = { [weak self] direction in self?.swiped(direction) }
        gestures.update()
    }

    private func swiped(_ direction: SwipeReader.Direction) {
        switch direction {
        case .down:
            expand()
        case .up:
            break
        case .left, .right:
            guard Prefs.showMusic, services.nowPlaying.track != nil else { return }
            let next = direction == .left
            services.nowPlaying.send(next ? .next : .previous)
            if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            showPeek(NotchActivity(symbol: next ? "forward.fill" : "backward.fill", text: next ? "Next" : "Previous", tint: .accent, wide: true, kind: .music), for: 1)
        }
    }

    /// Sections grow and shrink with what is in them, on every display.
    private func followNeeds() {
        LyricsService.shared.$isShown.combineLatest(LyricsService.shared.$synced, LyricsService.shared.$plain)
            .map { shown, synced, plain in shown && (synced != nil || plain != nil) }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] roomy in self?.setRoomy(.music, roomy) }
            .store(in: &cancellables)
        services.buddy.$turns.map { !$0.isEmpty }.removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] has in self?.setRoomy(.buddy, has) }
            .store(in: &cancellables)
        services.agents.$requests.map { !$0.isEmpty }.removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] has in self?.setRoomy(.agents, has) }
            .store(in: &cancellables)
        services.agents.$requests.map(\.first).combineLatest(services.agents.$sessions.map { !$0.isEmpty })
            .receive(on: RunLoop.main)
            .sink { [weak self] request, hasSessions in
                // Once it is on screen it says so itself.
                guard let self, let request, !(self.model.isExpanded && self.model.tab == .agents) else { return }
                self.fit(.agents, to: RequestCard.height(for: request, width: self.model.expandedSize.width, hasSessions: hasSessions))
            }
            .store(in: &cancellables)
        model.fit = { [weak self] tab, height in self?.fit(tab, to: height) }
        model.$tab.removeDuplicates()
            .sink { [weak self] tab in self?.resizeOpenPanel(for: tab) }
            .store(in: &cancellables)
    }

    /// Whether Claude's question is what you see here right now: the open section, or this very line in the closed notch.
    func isAsking(_ code: String) -> Bool {
        guard let panel, panel.isVisible else { return false }
        if model.isExpanded { return model.tab == .agents }
        return model.activity?.kind == .agents && model.activity?.code == code
    }

    /// A copy on another display: same live activities as the main notch, its own panel to open.
    func startMirror(of source: NotchWindowController) {
        startGlow()
        layout()
        observeSystem()
        followNeeds()
        model.requestExpand = { [weak self] in self?.expand() }
        model.requestCollapse = { [weak self] in self?.collapseForPaste() }
        source.model.$activity
            .receive(on: RunLoop.main)
            .sink { [weak self] activity in
                guard let self, activity != self.model.activity else { return }
                withAnimation(Motion.spring(response: 0.42, dampingFraction: 0.78)) { self.model.activity = activity }
                if !self.model.isExpanded { self.applyFrame() }
                self.applyVisibility()
            }
            .store(in: &cancellables)
        startPointerPolling()
        startGestures()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        gestures.stop()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        cancellables.removeAll()
        askLight?.invalidate()
        askLight = nil
        light.close()
        panel?.orderOut(nil)
        panel = nil
    }

    private func startPointerPolling() {
        // Polling the pointer position needs no permissions and keeps working while you drag a file from another app.
        let timer = Timer(timeInterval: 0.08, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    @objc private func dismissRequested() { dismiss() }
    @objc private func keyboardNeeded() { collapseForPaste() }

    private func observeSystem() {
        NotificationCenter.default.addObserver(self, selector: #selector(dismissRequested), name: .notchDismiss, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardNeeded), name: .buddyNeedsKeyboard, object: nil)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(frontAppChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(frontAppChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensChanged), name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensChanged), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(motionSettingChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    /// Settings changed: tabs, width, display rules.
    func settingsChanged() {
        panel?.sharingType = Prefs.hideFromCapture ? .none : .readOnly
        model.tabs = Prefs.visibleTabs
        if !model.tabs.contains(model.tab) { model.tab = .home }
        model.panelWidth = Prefs.panelWidth.points
        layout()
        updateVisibility()
        gestures.update()
        if fixedScreen == nil { LyricsService.shared.update(track: services.nowPlaying.track, embedded: services.nowPlaying.lyrics) }
        recomputeActivity()
    }

    @objc private func motionSettingChanged() {
        // Springs read the setting each time, so nothing to rebuild.
    }

    // MARK: Full screen and hidden apps

    @objc private func frontAppChanged() {
        updateVisibility()
        // The front app decides whether "what's playing" is worth showing.
        recomputeActivity()
        // A space change (three-finger swipe, entering or leaving full screen) is announced before its
        // animation ends, and a slow swipe can take seconds. Look again a few times as it settles.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(updateVisibility), object: nil)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(recheckAfterSpaceChange), object: nil)
        for delay in [0.35, 0.9, 1.8, 3.5] {
            perform(#selector(recheckAfterSpaceChange), with: nil, afterDelay: delay)
        }
    }

    @objc private func recheckAfterSpaceChange() {
        updateVisibility()
        recomputeActivity()
    }

    @objc func updateVisibility() {
        let front = NSWorkspace.shared.frontmostApplication
        var next: Suppression = .none
        suppressedByFullScreen = false
        if let id = front?.bundleIdentifier, Prefs.hiddenApps.contains(id) {
            next = .hidden
        } else if Prefs.fullScreenMode != .show, let screen, let pid = front?.processIdentifier,
                  pid != ProcessInfo.processInfo.processIdentifier, Self.isFullScreen(pid: pid, on: screen) {
            next = Prefs.fullScreenMode == .hide ? .hidden : .activitiesOnly
            suppressedByFullScreen = true
        }
        if next != suppression {
            let why = next == .none ? "shown" : (suppressedByFullScreen ? "full screen app" : "app on the hide list")
            Log.info("visibility", "\(suppression) -> \(next) (\(why)), front app \(front?.bundleIdentifier ?? "none")")
        }
        suppression = next
        model.expandSuppressed = next != .none
        if next != .none, model.isExpanded, !model.isPinned { collapse() }
        applyVisibility()
    }

    private func applyVisibility() {
        guard let panel else { return }
        var visible: Bool
        switch suppression {
        case .none: visible = true
        case .activitiesOnly: visible = model.activity != nil || model.isExpanded
        case .hidden: visible = model.isExpanded && model.isPinned
        }
        // A waiting Claude Code request shows over full screen apps when it follows the pointer.
        let urgentAsk = model.activity?.kind == .agents && model.activity?.deadline != nil
        if !visible, suppressedByFullScreen, urgentAsk, Prefs.agentsFollowPointer { visible = true }
        // With the macOS pop-ups replaced, this is the only place the volume or brightness shows.
        if let kind = model.activity?.kind, kind == .volume || kind == .brightness, SystemHUD.shared.isOn { visible = true }
        if visible {
            if !panel.isVisible { panel.orderFrontRegardless() }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    /// Whether the app is in full screen on this display, from the window list.
    /// Window positions are readable without the Screen Recording permission.
    ///
    /// On a display with a camera notch, a full screen window usually starts below the notch, so it is
    /// shorter than the display. That counts too, as long as the menu bar is gone (a window that is only
    /// maximized still has the menu bar above it).
    private static func isFullScreen(pid: pid_t, on screen: NSScreen) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        // Window bounds are in global top-left coordinates, like CGDisplayBounds.
        var display = CGRect(origin: .zero, size: screen.frame.size)
        if let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
            display = CGDisplayBounds(id)
        }
        let notch = screen.safeAreaInsets.top
        var coversAll = false
        var coversBelowNotch = false
        var menuBarShowing = false
        for window in windows {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  let layer = window[kCGWindowLayer as String] as? Int else { continue }
            if layer == Int(CGWindowLevelForKey(.mainMenuWindow)) {
                // The menu bar: a full-width strip at the top of this display.
                if rect.width >= display.width - 1, abs(rect.minY - display.minY) < 1, rect.height < 80,
                   abs(rect.minX - display.minX) < 1 {
                    menuBarShowing = true
                }
                continue
            }
            guard layer == 0, (window[kCGWindowOwnerPID as String] as? pid_t) == pid else { continue }
            guard rect.width >= display.width - 1, display.intersects(rect) else { continue }
            if rect.height >= display.height - 1 { coversAll = true }
            if notch > 0, rect.minY <= display.minY + notch + 1, rect.maxY >= display.maxY - 1 { coversBelowNotch = true }
        }
        return coversAll || (coversBelowNotch && !menuBarShowing)
    }

    /// For the energy log: what the notch has on screen, in a few words.
    var whatIsShowing: String {
        var parts: [String] = []
        if suppression != .none { parts.append("hidden for a full screen app") }
        else if model.isExpanded { parts.append("open on \(model.tab.rawValue)") }
        else if let activity = model.activity { parts.append("closed, showing \(activity.kind)\(activity.showsBars ? " with moving bars" : "")") }
        else { parts.append("closed, nothing showing") }
        if services.buddy.isBusy { parts.append("Buddy busy") }
        if services.nowPlaying.track?.isPlaying == true { parts.append("music playing") }
        if services.timer.isRunning { parts.append("timer running") }
        return parts.joined(separator: ", ")
    }

    func setPinned(_ pinned: Bool) {
        model.isPinned = pinned
        if pinned { expand() } else { collapse() }
    }

    /// Opens the panel on a tab, and keeps it open for a while even if the pointer is elsewhere.
    func show(tab: NotchTab, holdFor seconds: TimeInterval = 0) {
        tabChosen = true
        model.tab = tab
        if seconds > 0 { holdOpenUntil = Date().addingTimeInterval(seconds) }
        expand()
    }

    /// The clipboard shortcut: open on Clipboard with the search field ready for typing.
    /// The panel takes keys without activating GoldenNotch, so the app you were in still gets the paste.
    func showClipboard() {
        show(tab: .clipboard, holdFor: 30)
        panel?.makeKey()
        model.clipboardFocusRequest += 1
    }

    /// The Search shortcut: open on Search, ready for typing. Pressing it again closes the panel.
    func showSearch() {
        if model.isExpanded, model.tab == .search {
            model.isPinned = false
            holdOpenUntil = nil
            collapse()
            return
        }
        show(tab: .search, holdFor: 30)
        panel?.makeKey()
        model.searchFocusRequest += 1
    }

    /// Closes the panel after Search opened something, or after a swipe up. The pointer is often still on it.
    func dismiss() {
        model.isPinned = false
        holdOpenUntil = nil
        waitForLeave = true
        collapse()
    }

    func showPeek(_ activity: NotchActivity, for seconds: TimeInterval = 2.5) {
        peek = activity
        recomputeActivity()
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(clearPeek), object: nil)
        perform(#selector(clearPeek), with: nil, afterDelay: seconds)
    }

    @objc private func clearPeek() {
        peek = nil
        recomputeActivity()
    }

    @objc private func hotKeyPressed(_ note: Notification) {
        guard (note.userInfo?["id"] as? UInt32) == Self.toggleHotKeyID else { return }
        if model.isExpanded {
            model.isPinned = false
            holdOpenUntil = nil
            collapse()
        } else {
            model.isPinned = true
            expand()
        }
    }

    // MARK: Live activity

    func recomputeActivity() {
        let buddy = services.buddy
        let timer = services.timer
        // Candidates in priority order; the first one whose kind is allowed in Settings wins.
        var candidates: [NotchActivity?] = []
        // A volume or brightness key was just pressed and macOS shows nothing for it, so the answer can't wait.
        if let peek, peek.kind == .volume || peek.kind == .brightness { candidates.append(peek) }

        // With Buddy shown beside the pointer, "Listening" and "Thinking" appear there, not at the notch.
        // What Buddy can see (the screen, a window) is always shown here.
        let beside = Prefs.buddyCompanion
        if buddy.review != nil {
            candidates.append(NotchActivity(symbol: BuddyLight.symbolName, text: "Buddy asks first", tint: .gold, wide: true, kind: .buddy))
        } else if buddy.controlling {
            candidates.append(NotchActivity(symbol: buddy.isWaitingForYou ? "pause.fill" : "cursorarrow.motionlines",
                                            text: buddy.isWaitingForYou ? "Paused · you're using the Mac" : "Buddy is in control · Esc stops",
                                            tint: .privacy, wide: true, kind: .buddy))
        } else if buddy.phase == .listening, !beside {
            candidates.append(NotchActivity(symbol: "mic.fill", text: "Listening", tint: .gold, wide: true, kind: .buddy))
        } else if buddy.isReadingWindow, buddy.isCapturingScreen {
            candidates.append(NotchActivity(symbol: "camera.viewfinder", text: "Looking and reading", tint: .privacy, wide: true, kind: .buddy))
        } else if buddy.isReadingWindow {
            candidates.append(NotchActivity(symbol: "macwindow", text: "Reading this window", tint: .privacy, wide: true, kind: .buddy))
        } else if buddy.isCapturingScreen {
            candidates.append(NotchActivity(symbol: "camera.viewfinder", text: "Looking", tint: .privacy, wide: true, kind: .buddy))
        } else if let walk = buddy.walkthrough {
            candidates.append(NotchActivity(symbol: "cursorarrow.click", text: "Step \(walk.index + 1) of \(walk.steps.count)", tint: .info, wide: true, kind: .buddy))
        } else if (buddy.phase == .thinking || buddy.phase == .answering), !beside {
            candidates.append(NotchActivity(symbol: BuddyLight.symbolName, text: "Thinking", tint: .white, wide: true, kind: .buddy))
        }
        if let ask = agentActivity?(.urgent) { candidates.append(ask) }
        if DrawingBoard.shared.isShowing {
            candidates.append(NotchActivity(symbol: "scribble", text: "Drawing · Esc clears", tint: .info, wide: true, kind: .buddy))
        }
        if services.eyeBreak.isOnBreak {
            candidates.append(NotchActivity(
                symbol: "eye.fill",
                text: "\(services.eyeBreak.breakSecondsLeft)s",
                tint: .cyan,
                wide: true,
                detail: "Look at something 20 feet away",
                kind: .eyeBreak
            ))
        }
        candidates.append(peek)
        if let meeting = meetingActivity?() { candidates.append(meeting) }
        if timer.isRunning {
            candidates.append(NotchActivity(symbol: timer.isPaused ? "pause.fill" : "timer", text: timer.displayText, tint: .info, wide: timer.remaining >= 3600, kind: .timer))
        }
        if Stopwatch.shared.isRunning {
            let seconds = Stopwatch.shared.seconds
            candidates.append(NotchActivity(symbol: "stopwatch", text: TimeText.clock(Double(seconds)), tint: .info, wide: seconds >= 3600, kind: .timer))
        }
        if let working = agentActivity?(.ongoing) { candidates.append(working) }
        candidates.append(DownloadWatcher.activity(for: DownloadWatcher.shared.items))
        // The microphone is on for as long as this shows.
        if buddy.handsFree {
            candidates.append(NotchActivity(symbol: "waveform", text: "Hands-free", tint: .gold, wide: true, kind: .buddy))
        }
        if SystemSignals.shared.isRecording {
            candidates.append(NotchActivity(symbol: "record.circle", text: "Recording", tint: .red, wide: true, kind: .status))
        }
        if let track = services.nowPlaying.track, track.isPlaying, Prefs.showMusic, !playerIsInFront(track) {
            candidates.append(NotchActivity(symbol: "music.note", tint: .accent, showsBars: true, showsArtwork: services.nowPlaying.artwork != nil,
                                            detail: LyricsService.shared.currentLine, kind: .music))
        }
        if services.caffeinate.isActive {
            candidates.append(NotchActivity(symbol: "cup.and.saucer.fill", text: "Awake", tint: .yellow, wide: true, kind: .awake))
        }
        if !services.shelf.items.isEmpty {
            candidates.append(NotchActivity(symbol: "tray.full.fill", text: "\(services.shelf.items.count)", tint: .info, kind: .shelf))
        }
        if Prefs.privacyDot, model.micInUse || model.cameraInUse {
            // Alone it's just the symbol and a small dot; with anything else showing, the dot rides along on the right.
            candidates.append(NotchActivity(
                symbol: model.cameraInUse ? "video.fill" : "mic.fill",
                tint: .privacy,
                kind: .privacy
            ))
        }
        // Last: Claude usage stays beside the notch whenever nothing else is showing.
        if let claude = claudeActivity() { candidates.append(claude) }
        let activity = candidates.compactMap { $0 }.first { Prefs.activityAllowed($0.kind) }

        guard activity != model.activity else { return }
        let oldSize = model.collapsedSize
        // A bigger window is laid out before the shape animates, so the shape grows out of the notch
        // instead of sliding in from the window's old left edge.
        let newSize = model.collapsedSize(for: activity)
        let grows = newSize.width >= oldSize.width && newSize.height >= oldSize.height
        if grows, !model.isExpanded, let panel {
            resizeWithoutAnimation(panel, to: frame(for: newSize))
        }
        withAnimation(Motion.spring(response: 0.42, dampingFraction: 0.78)) {
            model.activity = activity
        }
        applyVisibility()
        guard !model.isExpanded, panel != nil else { return }
        if grows {
            // Already sized above.
        } else {
            // Shrink the window after the shape has animated smaller.
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
            perform(#selector(finishCollapse), with: nil, afterDelay: 0.45)
        }
    }

    /// Your plan's session and weekly limits ("42% · 18%"), or today's Claude Code tokens when the
    /// limits can't be read. Amber past 75% of either limit, red past 90%.
    private func claudeActivity() -> NotchActivity? {
        let usage = ClaudeUsage.shared
        guard let text = usage.notchText else { return nil }
        return NotchActivity(symbol: ClaudeMark.symbolName, text: text, tint: Self.claudeTint(usage.topLimit),
                             wide: text.contains("·"), kind: .claude)
    }

    /// Gray normally; amber past 75% of either limit, red past 90%.
    static func claudeTint(_ top: Double) -> ActivityTint {
        top >= 0.9 ? .needsYou : top >= 0.75 ? .yellow : .white
    }

    /// You're looking at the app that's playing (a movie in the browser, the Music window), so the notch
    /// doesn't need to repeat it. Off with "Hide what's playing while its app is in front".
    private func playerIsInFront(_ track: NowPlayingService.Track) -> Bool {
        guard Prefs.quietWhenPlayerInFront, let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        let player = track.player.bundleID
        // Browsers and some players report a helper process, like com.google.Chrome.helper.
        return player == front || player.hasPrefix(front + ".")
    }

    private func trackChanged(_ track: NowPlayingService.Track?) {
        guard Prefs.trackChangePeek, Prefs.showMusic, let track, track.isPlaying, !model.isExpanded,
              !playerIsInFront(track) else { return }
        showPeek(NotchActivity(symbol: "music.note", tint: .accent, wide: true, showsBars: true, showsArtwork: true,
                               detail: track.title, subtitle: track.artist.isEmpty ? nil : track.artist, kind: .music), for: 3.5)
    }

    private func shelfCountChanged(_ count: Int) {
        if count > lastShelfCount, !model.isExpanded {
            let added = count - lastShelfCount
            showPeek(NotchActivity(symbol: "tray.and.arrow.down.fill", text: added == 1 ? "Added" : "+\(added)", tint: .info, wide: true, kind: .shelf))
        }
        lastShelfCount = count
    }

    private func batteryChanged(_ state: BatteryMonitor.State) {
        defer { lastBattery = state }
        // macOS takes a minute or so to estimate a charge; say when it will hit 80% and full once it knows.
        if pendingChargeNote, !state.isPluggedIn { pendingChargeNote = false }
        if pendingChargeNote, Prefs.batteryAlerts, state.isCharging, let line = state.milestoneLine() {
            pendingChargeNote = false
            showPeek(NotchActivity(symbol: "bolt.fill", text: "\(state.percent)%", tint: .green, wide: true,
                                   level: Double(state.percent) / 100, detail: line, kind: .charging), for: 5)
        }
        guard Prefs.batteryAlerts, state.hasBattery, let previous = lastBattery, previous.hasBattery else { return }
        if state.isPluggedIn && !previous.isPluggedIn {
            showPeek(NotchActivity(symbol: "bolt.fill", text: "\(state.percent)%", tint: .green, wide: true, level: Double(state.percent) / 100, kind: .charging), for: 3)
            pendingChargeNote = true
        } else if !state.isPluggedIn {
            for threshold in [10, 20] where previous.percent > threshold && state.percent <= threshold {
                showPeek(NotchActivity(symbol: "battery.25", text: "\(state.percent)%", tint: .red, wide: true, detail: "Low battery. \(state.summary)", kind: .lowBattery), for: 5)
                break
            }
        }
    }

    // MARK: Layout

    @objc private func screensChanged(_ note: Notification) {
        Log.info("displays", note.name == NSWorkspace.didWakeNotification ? "Woke from sleep" : (note.name == NSWorkspace.screensDidWakeNotification ? "Displays woke" : "Displays changed"))
        settleAfterScreenChange()
        // Displays report their final arrangement a moment after waking or being plugged in.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(settleAfterScreenChange), object: nil)
        perform(#selector(settleAfterScreenChange), with: nil, afterDelay: 1.5)
    }

    @objc private func settleAfterScreenChange() {
        let screens = NSScreen.screens.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" }.joined(separator: ", ")
        Log.info("displays", "Layout for \(screens.isEmpty ? "no displays" : screens)")
        layout()
        updateVisibility()
        recomputeActivity()
    }

    private func targetScreen() -> NSScreen? {
        if let fixedScreen { return fixedScreen }
        if Prefs.showOn == .pointer || followPointer {
            let point = NSEvent.mouseLocation
            if let under = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) { return under }
        }
        return NotchGeometry.preferredScreen()
    }

    private func layout() {
        guard let target = targetScreen() else { return }
        let geometry = NotchGeometry.make(for: target)
        screen = geometry.screen
        model.hasNotch = geometry.hasNotch
        model.notchSize = geometry.notchSize
        model.topInset = geometry.topInset

        if panel == nil {
            let newPanel = NotchPanel(contentRect: windowFrame())
            let root = NotchRootView(
                model: model,
                services: services,
                openSettings: { [weak self] in self?.onOpenSettings?() }
            )
            let hosting = FirstMouseHostingView(rootView: root)
            hosting.sizingOptions = []
            newPanel.contentView = hosting
            newPanel.sharingType = Prefs.hideFromCapture ? .none : .readOnly
            panel = newPanel
        }

        applyFrame()
        applyVisibility()
    }

    private func frame(for size: CGSize) -> NSRect {
        guard let screen else { return .zero }
        let f = screen.frame
        return NSRect(
            x: (f.midX - size.width / 2).rounded(),
            y: f.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// The window: exactly the collapsed shape, or the open panel plus room for its shadow.
    private func windowFrame(expanded: Bool? = nil) -> NSRect {
        if expanded ?? model.isExpanded {
            let size = model.expandedSize
            let pad = NotchViewModel.shadowPad
            return frame(for: CGSize(width: size.width + pad * 2, height: size.height + pad))
        }
        return frame(for: model.collapsedSize)
    }

    /// Resizes the window and lets SwiftUI lay out the new size right away, outside any animation.
    private func resizeWithoutAnimation(_ panel: NSPanel, to frame: NSRect) {
        guard panel.frame != frame else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            panel.setFrame(frame, display: false)
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
        }
    }

    private func applyFrame() {
        guard let panel else { return }
        let target = windowFrame()
        if panel.frame != target {
            panel.setFrame(target, display: true)
        }
    }

    // MARK: Expand and collapse

    /// What is in a section needs this much room.
    private func fit(_ tab: NotchTab, to height: CGFloat) {
        guard model.fitted[tab] != height else { return }
        var next = model.fitted
        next[tab] = height
        growOpenPanel(to: NotchViewModel.contentHeight(for: model.tab, roomy: model.roomyTabs, fitted: next))
        withAnimation(Motion.spring(response: 0.38, dampingFraction: 0.86)) { model.fitted = next }
        settleOpenPanel()
    }

    private func setRoomy(_ tab: NotchTab, _ roomy: Bool) {
        guard model.roomyTabs.contains(tab) != roomy else { return }
        var next = model.roomyTabs
        if roomy { next.insert(tab) } else { next.remove(tab) }
        growOpenPanel(to: NotchViewModel.contentHeight(for: model.tab, roomy: next, fitted: model.fitted))
        withAnimation(Motion.spring(response: 0.38, dampingFraction: 0.86)) { model.roomyTabs = next }
        settleOpenPanel()
    }

    /// The open panel is about to show `tab`: make the window tall enough first, trim it afterwards.
    private func resizeOpenPanel(for tab: NotchTab) {
        growOpenPanel(to: NotchViewModel.contentHeight(for: tab, roomy: model.roomyTabs, fitted: model.fitted))
        settleOpenPanel()
    }

    private func growOpenPanel(to contentHeight: CGFloat) {
        guard model.isExpanded, let panel else { return }
        var size = model.expandedSize
        size.height = max(size.height, model.topInset + NotchViewModel.contentTopGap + contentHeight)
        let pad = NotchViewModel.shadowPad
        let target = frame(for: CGSize(width: size.width + pad * 2, height: size.height + pad))
        if target.height > panel.frame.height { resizeWithoutAnimation(panel, to: target) }
    }

    /// Once the shape has finished changing height, the window shrinks back to fit it.
    private func settleOpenPanel() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.model.isExpanded else { return }
            self.applyFrame()
        }
    }

    @objc private func expandForDrop() {
        tabChosen = true
        model.tab = .shelf
        expand()
    }

    /// Escape closes the open notch. `unpin` also closes a pinned one (when you pressed it in the notch).
    @discardableResult
    func closeForEscape(unpin: Bool) -> Bool {
        guard model.isExpanded, unpin || !model.isPinned else { return false }
        if model.isPinned { model.isPinned = false }
        holdOpenUntil = nil
        waitForLeave = true
        collapse()
        return true
    }

    /// The panel window, so Escape pressed in it can be told apart from Escape in other apps.
    var panelWindow: NSWindow? { panel }

    /// True when whoever is opening the panel already picked the section to show.
    private var tabChosen = false

    private func expand() {
        let chosen = tabChosen
        tabChosen = false
        // Opened by hand while Buddy is talking or working: show what it is saying.
        if !chosen, !model.isExpanded, services.buddy.canBeStopped, model.tabs.contains(.buddy) { model.tab = .buddy }
        waitForLeave = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
        outsideSince = nil
        panel?.takesKeyboard = true
        guard !model.isExpanded, let panel else { return }
        // Grow the window first (it is transparent), then animate the black shape inside it.
        // The window's new size is laid out before the animation starts; otherwise SwiftUI animates
        // the shape from the window's old position too, and it looks like it grows from the left.
        resizeWithoutAnimation(panel, to: windowFrame(expanded: true))
        services.shelf.refresh()
        if Prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.model.isExpanded else { return }
            withAnimation(Motion.spring(response: 0.44, dampingFraction: 0.74)) {
                self.model.isExpanded = true
            }
        }
    }

    /// Something from the notch is about to be pasted into the app in front, so that app needs the
    /// keyboard back. A pinned notch stays open and only lets go of the keyboard.
    private func collapseForPaste() {
        holdOpenUntil = nil
        guard model.isPinned, model.isExpanded else {
            // The pointer is still on the notch; wait for it to leave before opening again.
            waitForLeave = true
            collapse()
            return
        }
        model.isTyping = false
        panel?.giveUpKeyboard()
        DispatchQueue.main.asyncAfter(deadline: .now() + ClipboardPaster.longestWait + 0.2) { [weak self] in
            guard let self, self.model.isExpanded else { return }
            self.panel?.takesKeyboard = true
        }
    }

    private func collapse() {
        guard model.isExpanded else { return }
        model.isTyping = false
        panel?.makeFirstResponder(nil)
        panel?.giveUpKeyboard()
        withAnimation(Motion.spring(response: 0.36, dampingFraction: 0.88)) {
            model.isExpanded = false
        }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
        perform(#selector(finishCollapse), with: nil, afterDelay: 0.45)
    }

    @objc private func finishCollapse() {
        guard !model.isExpanded else { return }
        if relayoutAfterCollapse {
            relayoutAfterCollapse = false
            layout()
        } else {
            applyFrame()
        }
    }

    // MARK: Pointer tracking

    @objc private func tick() {
        guard let screen, panel != nil else { return }
        let point = NSEvent.mouseLocation
        let now = Date()

        // While the notch is hidden for a full screen app, keep checking that it should still be.
        // macOS doesn't always say when a swipe between spaces has finished.
        if suppression != .none, now.timeIntervalSince(lastSuppressionCheck) > 1.2 {
            lastSuppressionCheck = now
            updateVisibility()
        }

        // "Display with the pointer": follow the pointer to another display while closed.
        if fixedScreen == nil, !model.isExpanded, Prefs.showOn == .pointer || followPointer, !NSMouseInRect(point, screen.frame, false),
           NSScreen.screens.contains(where: { NSMouseInRect(point, $0.frame, false) }) {
            layout()
            return
        }

        if model.isExpanded {
            insideSince = nil
            let area = frame(for: model.expandedSize).insetBy(dx: -6, dy: -6)
            let held = model.isDropTargeted || model.isPinned || model.isTyping || services.buddy.isBusy
                || (holdOpenUntil.map { $0 > now } ?? false)
            if area.contains(point) {
                outsideSince = nil
                // Once you've looked at it, it closes normally when you move away.
                holdOpenUntil = nil
                return
            }
            if held {
                outsideSince = nil
                return
            }
            if let since = outsideSince {
                if now.timeIntervalSince(since) > 0.3 {
                    outsideSince = nil
                    collapse()
                }
            } else {
                outsideSince = now
            }
        } else {
            // A slightly larger target than the notch itself, but never reaching onto a screen above this one.
            let area = frame(for: model.collapsedSize).insetBy(dx: -10, dy: -10)
            let hovering = area.contains(point) && point.y <= screen.frame.maxY
            if hovering != model.isHovering {
                withAnimation(Motion.spring(response: 0.3, dampingFraction: 0.7)) { model.isHovering = hovering }
            }
            if waitForLeave {
                if !hovering { waitForLeave = false }
                insideSince = nil
                return
            }
            if hovering && !model.expandSuppressed && Prefs.hoverOpens {
                if let since = insideSince {
                    if now.timeIntervalSince(since) >= Prefs.hoverDelay {
                        insideSince = nil
                        expand()
                    }
                } else {
                    insideSince = now
                    if Prefs.hoverDelay <= 0 { expand() }
                }
            } else {
                insideSince = nil
            }
        }
    }
}
