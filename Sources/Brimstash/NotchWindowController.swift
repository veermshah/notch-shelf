import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

// MARK: Shared state

enum NotchTab: String, CaseIterable, Identifiable {
    case home
    case media
    case clipboard
    case timer
    case mirror
    case buddy

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .media: return "music.note"
        case .clipboard: return "doc.on.clipboard"
        case .timer: return "timer"
        case .mirror: return "camera.fill"
        case .buddy: return "sparkles"
        }
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .media: return "Music and calendar"
        case .clipboard: return "Clipboard history"
        case .timer: return "Timer"
        case .mirror: return "Mirror"
        case .buddy: return "Buddy (Claude)"
        }
    }
}

enum ActivityTint: Equatable {
    case white, green, red, orange, purple, blue

    var color: Color {
        switch self {
        case .white: return .white
        case .green: return .green
        case .red: return .red
        case .orange: return .orange
        case .purple: return .purple
        case .blue: return .blue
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
}

/// Shared state between the window controller and the SwiftUI views.
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    @Published var isDropTargeted = false
    @Published var isPinned = false
    @Published var isTyping = false
    @Published var hasNotch = true
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var topInset: CGFloat = 32
    @Published var tab: NotchTab = .home
    @Published var activity: NotchActivity?

    static let contentHeight: CGFloat = 158
    static let expandedWidth: CGFloat = 700

    var collapsedSize: CGSize {
        guard let activity else { return notchSize }
        if hasNotch {
            let side: CGFloat = activity.wide ? 96 : 40
            return CGSize(width: notchSize.width + side * 2, height: notchSize.height)
        }
        return CGSize(width: activity.wide ? 240 : 150, height: 24)
    }

    var collapsedSideWidth: CGFloat {
        hasNotch ? (collapsedSize.width - notchSize.width) / 2 : collapsedSize.width / 2
    }

    var expandedSize: CGSize {
        CGSize(width: max(Self.expandedWidth, notchSize.width + 320), height: topInset + Self.contentHeight)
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
    private var screen: NSScreen?
    private var pollTimer: Timer?
    private var outsideSince: Date?
    private var insideSince: Date?
    private var holdOpenUntil: Date?
    private var peek: NotchActivity?
    private var lastBattery: BatteryMonitor.State?
    private var lastShelfCount: Int
    private var cancellables = Set<AnyCancellable>()

    static let toggleHotKeyID: UInt32 = 2

    var isPinned: Bool { model.isPinned }

    init(services: NotchServices) {
        self.services = services
        lastShelfCount = services.shelf.items.count
        super.init()
    }

    func start() {
        layout()

        // Recompute the collapsed live activity whenever something it shows changes.
        let changes: [AnyPublisher<Void, Never>] = [
            services.timer.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.nowPlaying.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.buddy.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            services.shelf.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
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
                self.services.nowPlaying.setFastPolling(expanded && tab == .media)
                if expanded && tab == .media { self.services.calendar.refresh() }
            }
            .store(in: &cancellables)

        services.timer.onFinish = { [weak self] in
            self?.showPeek(NotchActivity(symbol: "bell.fill", text: "Time's up", tint: .orange, wide: true), for: 6)
        }
        services.buddy.onShowPanel = { [weak self] in
            self?.show(tab: .buddy, holdFor: 8)
        }
        services.buddy.onAnswered = { [weak self] in
            self?.show(tab: .buddy, holdFor: 12)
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

        // Polling the pointer position needs no permissions and keeps working while you drag a file from another app.
        let timer = Timer(timeInterval: 0.08, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer

        recomputeActivity()
    }

    func setPinned(_ pinned: Bool) {
        model.isPinned = pinned
        if pinned { expand() } else { collapse() }
    }

    /// Opens the panel on a tab, and keeps it open for a while even if the pointer is elsewhere.
    func show(tab: NotchTab, holdFor seconds: TimeInterval = 0) {
        model.tab = tab
        if seconds > 0 { holdOpenUntil = Date().addingTimeInterval(seconds) }
        expand()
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

    private func recomputeActivity() {
        let buddy = services.buddy
        let timer = services.timer
        var activity: NotchActivity?

        if buddy.phase == .listening {
            activity = NotchActivity(symbol: "mic.fill", text: "Listening", tint: .red, wide: true)
        } else if buddy.isCapturingScreen {
            activity = NotchActivity(symbol: "camera.viewfinder", text: "Seeing screen", tint: .red, wide: true)
        } else if buddy.phase == .thinking || buddy.phase == .answering {
            activity = NotchActivity(symbol: "sparkles", text: "Thinking", tint: .purple, wide: true)
        } else if let peek {
            activity = peek
        } else if timer.isRunning {
            activity = NotchActivity(symbol: timer.isPaused ? "pause.fill" : "timer", text: timer.displayText, tint: .orange, wide: timer.remaining >= 3600)
        } else if let track = services.nowPlaying.track, track.isPlaying, Prefs.showMusic {
            activity = NotchActivity(symbol: "music.note", tint: .green, showsBars: true)
        } else if !services.shelf.items.isEmpty {
            activity = NotchActivity(symbol: "tray.full.fill", text: "\(services.shelf.items.count)")
        }

        guard activity != model.activity else { return }
        let oldSize = model.collapsedSize
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            model.activity = activity
        }
        guard !model.isExpanded, let panel else { return }
        let newSize = model.collapsedSize
        if newSize.width >= oldSize.width {
            panel.setFrame(frame(for: newSize), display: true)
        } else {
            // Shrink the window after the shape has animated smaller.
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
            perform(#selector(finishCollapse), with: nil, afterDelay: 0.4)
        }
    }

    private func shelfCountChanged(_ count: Int) {
        if count > lastShelfCount, !model.isExpanded {
            let added = count - lastShelfCount
            showPeek(NotchActivity(symbol: "tray.and.arrow.down.fill", text: added == 1 ? "Added" : "Added \(added)", tint: .blue, wide: true))
        }
        lastShelfCount = count
    }

    private func batteryChanged(_ state: BatteryMonitor.State) {
        defer { lastBattery = state }
        guard Prefs.batteryAlerts, state.hasBattery, let previous = lastBattery, previous.hasBattery else { return }
        if state.isPluggedIn && !previous.isPluggedIn {
            showPeek(NotchActivity(symbol: "bolt.fill", text: "\(state.percent)%", tint: .green, wide: true))
        } else if !state.isPluggedIn {
            for threshold in [10, 20] where previous.percent > threshold && state.percent <= threshold {
                showPeek(NotchActivity(symbol: "battery.25", text: "\(state.percent)% left", tint: .red, wide: true), for: 5)
                break
            }
        }
    }

    // MARK: Layout

    @objc private func screensChanged() {
        layout()
    }

    private func layout() {
        guard let geometry = NotchGeometry.current() else { return }
        screen = geometry.screen
        model.hasNotch = geometry.hasNotch
        model.notchSize = geometry.notchSize
        model.topInset = geometry.topInset

        if panel == nil {
            let newPanel = NotchPanel(contentRect: frame(for: model.collapsedSize))
            let root = NotchRootView(
                model: model,
                services: services,
                openSettings: { [weak self] in self?.onOpenSettings?() }
            )
            let hosting = FirstMouseHostingView(rootView: root)
            hosting.sizingOptions = []
            newPanel.contentView = hosting
            panel = newPanel
        }

        applyFrame()
        panel?.orderFrontRegardless()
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

    private func applyFrame() {
        guard let panel else { return }
        let size = model.isExpanded ? model.expandedSize : model.collapsedSize
        let target = frame(for: size)
        if panel.frame != target {
            panel.setFrame(target, display: true)
        }
    }

    // MARK: Expand and collapse

    @objc private func expandForDrop() {
        model.tab = .home
        expand()
    }

    private func expand() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
        outsideSince = nil
        guard !model.isExpanded, let panel else { return }
        // Grow the window first (it is transparent), then animate the black shape inside it.
        panel.setFrame(frame(for: model.expandedSize), display: true)
        services.shelf.refresh()
        if Prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
            model.isExpanded = true
        }
    }

    private func collapse() {
        guard model.isExpanded else { return }
        model.isTyping = false
        panel?.makeFirstResponder(nil)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) {
            model.isExpanded = false
        }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
        perform(#selector(finishCollapse), with: nil, afterDelay: 0.4)
    }

    @objc private func finishCollapse() {
        if !model.isExpanded { applyFrame() }
    }

    // MARK: Pointer tracking

    @objc private func tick() {
        guard let screen, panel != nil else { return }
        let point = NSEvent.mouseLocation
        let now = Date()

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
            if area.contains(point) && point.y <= screen.frame.maxY {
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
