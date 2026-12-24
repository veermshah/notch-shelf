import AppKit
import Carbon.HIToolbox
import Network

/// Small changes macOS makes without saying much: Focus, screen recording, Caps Lock, the keyboard language,
/// the network and unlocking. Each one can show in the notch for a moment; pick them in Settings.
enum StatusSignal: String, CaseIterable, Identifiable {
    case focus, recording, inputSource, capsLock, network, unlock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focus: return "Focus turning on or off"
        case .recording: return "The screen being recorded or shared"
        case .inputSource: return "Switching keyboard language"
        case .capsLock: return "Caps Lock"
        case .network: return "Going offline, and VPN"
        case .unlock: return "Unlocking the Mac"
        }
    }

    static let onByDefault: [StatusSignal] = [.focus, .recording, .inputSource]
}

/// Watches the signals that are turned on, and nothing else. No permission is needed for any of them.
final class SystemSignals: ObservableObject {
    static let shared = SystemSignals()

    /// Some app is recording or sharing the screen right now.
    @Published private(set) var isRecording = false
    /// Called on the main thread with something to show for a moment.
    var onChange: ((NotchActivity) -> Void)?

    private var active: Set<StatusSignal> = []
    private var distributed: [StatusSignal: [NSObjectProtocol]] = [:]
    private var pollTimer: Timer?
    private var capsLock = false
    private var recordingReadings = 0
    private var lastInputSource: String?
    private var monitor: NWPathMonitor?
    private var network: NetworkState?

    struct NetworkState: Equatable {
        var online: Bool
        var vpn: Bool
    }

    func update() {
        let wanted: Set<StatusSignal> = SnapshotMode.isActive || !Prefs.activityAllowed(.status) ? [] : Prefs.signals
        for signal in active.subtracting(wanted) { stop(signal) }
        for signal in wanted.subtracting(active) { start(signal) }
        active = wanted
        updatePolling()
    }

    private func start(_ signal: StatusSignal) {
        switch signal {
        case .focus:
            listen(.focus, "_NSDoNotDisturbEnabledNotification") { [weak self] in self?.say("moon.fill", "Focus on", .purple) }
            listen(.focus, "_NSDoNotDisturbDisabledNotification") { [weak self] in self?.say("moon", "Focus off", .white) }
        case .inputSource:
            lastInputSource = Self.inputSourceName()
            listen(.inputSource, kTISNotifySelectedKeyboardInputSourceChanged as String) { [weak self] in self?.inputSourceChanged() }
        case .unlock:
            listen(.unlock, "com.apple.screenIsUnlocked") { [weak self] in
                // The desktop takes a moment to appear.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.say("lock.open.fill", "Unlocked", .white) }
            }
        case .capsLock:
            capsLock = Self.capsLockIsOn
        case .recording:
            recordingReadings = 0
        case .network:
            startNetwork()
        }
    }

    private func stop(_ signal: StatusSignal) {
        for token in distributed[signal] ?? [] { DistributedNotificationCenter.default().removeObserver(token) }
        distributed[signal] = nil
        if signal == .recording, isRecording { isRecording = false }
        if signal == .network {
            monitor?.cancel()
            monitor = nil
            network = nil
        }
    }

    private func listen(_ signal: StatusSignal, _ name: String, _ action: @escaping () -> Void) {
        let token = DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in action() }
        distributed[signal, default: []].append(token)
    }

    private func say(_ symbol: String, _ text: String, _ tint: ActivityTint, detail: String? = nil) {
        onChange?(NotchActivity(symbol: symbol, text: text, tint: tint, wide: true, detail: detail, kind: .status))
    }

    // MARK: Caps Lock and screen recording, which send no news and have to be looked at

    private func updatePolling() {
        let interval: TimeInterval? = active.contains(.capsLock) ? 0.25 : (active.contains(.recording) ? 1.5 : nil)
        guard interval != pollTimer?.timeInterval else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        guard let interval else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.poll() }
        timer.tolerance = interval * 0.3
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private var lastRecordingCheck = Date.distantPast

    private func poll() {
        if active.contains(.capsLock) {
            let now = Self.capsLockIsOn
            if now != capsLock {
                capsLock = now
                say(now ? "capslock.fill" : "capslock", now ? "Caps on" : "Caps off", now ? .green : .white)
            }
        }
        if active.contains(.recording), Date().timeIntervalSince(lastRecordingCheck) >= 1.4 {
            lastRecordingCheck = Date()
            // Two readings in a row, so a single screenshot doesn't count as a recording.
            recordingReadings = Self.screenIsWatched ? recordingReadings + 1 : 0
            let now = recordingReadings >= 2
            if now != isRecording { isRecording = now }
        }
    }

    static var capsLockIsOn: Bool { CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift) }

    /// The window server knows when anything is capturing the screen. The call isn't in the public headers, so it's
    /// looked up at run time; without it, recordings just aren't shown.
    private static let screenWatcher: (@convention(c) () -> Bool)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(library, "CGSIsScreenWatcherPresent") ?? dlsym(library, "SLSIsScreenWatcherPresent") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Bool).self)
    }()

    static var canSeeRecording: Bool { screenWatcher != nil }
    static var screenIsWatched: Bool { screenWatcher?() ?? false }

    // MARK: Keyboard language

    static func inputSourceName() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) else { return nil }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }

    private func inputSourceChanged() {
        let name = Self.inputSourceName()
        guard let name, name != lastInputSource else { return }
        lastInputSource = name
        // The name is often too long for the side of the notch, so it gets the line below.
        say("globe", "Keyboard", .white, detail: name)
    }

    // MARK: Network

    private func startNetwork() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async { self?.networkChanged(NetworkState(online: online, vpn: Self.vpnIsOn)) }
        }
        monitor.start(queue: DispatchQueue(label: "goldennotch.network"))
        self.monitor = monitor
    }

    private func networkChanged(_ now: NetworkState) {
        let before = network
        network = now
        guard let before, let news = Self.news(from: before, to: now) else { return }
        say(news.symbol, news.text, news.tint)
    }

    /// What to say about a change, if anything. Losing the connection matters more than the VPN going with it.
    static func news(from old: NetworkState, to new: NetworkState) -> (symbol: String, text: String, tint: ActivityTint)? {
        if old.online != new.online {
            return new.online ? ("wifi", "Online", .green) : ("wifi.slash", "Offline", .needsYou)
        }
        guard old.vpn != new.vpn, new.online else { return nil }
        return new.vpn ? ("lock.shield.fill", "VPN on", .green) : ("lock.shield", "VPN off", .white)
    }

    /// A VPN adds its own network interface to the ones macOS sends traffic through.
    static var vpnIsOn: Bool {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = settings["__SCOPED__"] as? [String: Any] else { return false }
        return scoped.keys.contains(where: isVPNInterface)
    }

    static func isVPNInterface(_ name: String) -> Bool {
        ["utun", "ppp", "ipsec", "tap", "tun"].contains { name.hasPrefix($0) }
    }
}
