import AppKit
import CoreGraphics
import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac (and optionally the display) awake, like the `caffeinate` command.
/// Uses a power assertion that macOS releases automatically if GoldenNotch quits.
final class CaffeinateService: ObservableObject {
    enum Duration: Int, CaseIterable, Identifiable {
        case indefinitely = 0
        case fifteenMinutes = 15
        case oneHour = 60
        case twoHours = 120

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .indefinitely: return "Until I turn it off"
            case .fifteenMinutes: return "15 minutes"
            case .oneHour: return "1 hour"
            case .twoHours: return "2 hours"
            }
        }
    }

    @Published private(set) var isActive = false
    @Published private(set) var endsAt: Date?

    private var assertionID: IOPMAssertionID = 0
    private var stopTimer: Timer?

    func toggle() {
        if isActive { stop() } else { start(.indefinitely) }
    }

    func start(_ duration: Duration) {
        stop()
        let reason = "GoldenNotch is keeping your Mac awake" as CFString
        let type = (Prefs.caffeinateDisplay ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep) as CFString
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(type, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &id)
        guard result == kIOReturnSuccess else { return }
        assertionID = id
        isActive = true
        if duration != .indefinitely {
            let seconds = TimeInterval(duration.rawValue * 60)
            endsAt = Date().addingTimeInterval(seconds)
            let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.stop() }
            RunLoop.main.add(timer, forMode: .common)
            stopTimer = timer
        }
    }

    func stop() {
        stopTimer?.invalidate()
        stopTimer = nil
        endsAt = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        if isActive { isActive = false }
    }
}

/// The 20-20-20 rule: every 20 minutes of use, look at something 20 feet away for 20 seconds.
/// Counts only time you're actually at the Mac (it resets after 5 minutes idle).
final class EyeBreakService: ObservableObject {
    @Published private(set) var isOnBreak = false
    @Published private(set) var breakSecondsLeft = 0
    @Published private(set) var nextBreak: Date?

    /// Called when a break starts, so the notch can show it.
    var onBreakStart: (() -> Void)?
    var onBreakEnd: (() -> Void)?

    private var ticker: Timer?
    /// Time spent at the Mac since the last break, measured by the clock. (Counting timer ticks
    /// undercounted: macOS slows the timers of a background app like this one, so the 20 minutes
    /// could take far longer, or never arrive.)
    private var workedSeconds: TimeInterval = 0
    private var lastTick: Date?
    private var breakEndsAt: Date?
    private let interval: TimeInterval = 20 * 60
    private let breakLength: TimeInterval = 20

    func start() {
        guard ticker == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        // Waking from sleep counts as a rest.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.workedSeconds = 0
            self?.lastTick = Date()
        }
    }

    func skipBreak() {
        guard isOnBreak else { return }
        endBreak()
    }

    func startBreakNow() {
        guard Prefs.eyeBreaks else { return }
        workedSeconds = 0
        isOnBreak = true
        breakEndsAt = Date().addingTimeInterval(breakLength)
        breakSecondsLeft = Int(breakLength)
        nextBreak = nil
        NSSound(named: "Glass")?.play()
        onBreakStart?()
    }

    private func tick() {
        let now = Date()
        let elapsed = lastTick.map { now.timeIntervalSince($0) } ?? 0
        lastTick = now
        guard Prefs.eyeBreaks else {
            if isOnBreak { endBreak() }
            workedSeconds = 0
            if nextBreak != nil { nextBreak = nil }
            return
        }
        if isOnBreak {
            let left = max(Int((breakEndsAt ?? now).timeIntervalSince(now).rounded(.up)), 0)
            if left != breakSecondsLeft { breakSecondsLeft = left }
            if left <= 0 { endBreak() }
            return
        }
        // Five minutes without touching the keyboard or mouse, or a long gap (sleep), is a rest.
        if Self.idleSeconds() > 5 * 60 || elapsed > 5 * 60 {
            workedSeconds = 0
        } else {
            workedSeconds += max(elapsed, 0)
        }
        let next = now.addingTimeInterval(max(interval - workedSeconds, 0))
        if nextBreak.map({ abs($0.timeIntervalSince(next)) > 5 }) ?? true { nextBreak = next }
        if workedSeconds >= interval {
            startBreakNow()
        }
    }

    private func endBreak() {
        isOnBreak = false
        breakSecondsLeft = 0
        breakEndsAt = nil
        workedSeconds = 0
        onBreakEnd?()
    }

    /// Seconds since the last keyboard or mouse input. Needs no permission.
    static func idleSeconds() -> TimeInterval {
        let types: [CGEventType] = [.mouseMoved, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .leftMouseDragged]
        return types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }
}

/// Quick notes that live in the notch, saved as plain text on this Mac.
final class NotesStore: ObservableObject {
    @Published var text: String {
        didSet { scheduleSave() }
    }

    private let fileURL: URL
    private var saveWork: DispatchWorkItem?

    init(folder: URL) {
        fileURL = folder.appendingPathComponent("notes.txt")
        text = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let snapshot = text
        let url = fileURL
        let work = DispatchWorkItem {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? snapshot.write(to: url, atomically: true, encoding: .utf8)
        }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.6, execute: work)
    }
}

// MARK: Sample data for rendered screenshots

extension CaffeinateService {
    func preview(endsAt end: Date?) {
        isActive = true
        endsAt = end
    }
}

extension EyeBreakService {
    func preview(nextBreak next: Date) {
        isOnBreak = false
        nextBreak = next
    }
}
