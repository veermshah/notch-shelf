import AppKit
import CoreGraphics

/// Push-to-talk on Control and Option alone, like Clicky: hold both keys (and nothing else) for a moment
/// to talk, let go to ask.
///
/// It reads the modifier-key state that macOS shares with every app, so it needs no Accessibility or
/// Input Monitoring permission and never sees what you type. Only the timing of the last key press is read,
/// to tell a hold apart from a Control-Option shortcut: if another key goes down while you hold them
/// (Control-Option-N, the arrow keys), it doesn't start, or it stops without asking. Adding another
/// modifier (Command, for circle to search) also drops it without asking.
///
/// The same watcher, given Control, Option and Command, starts circle to search.
@MainActor
final class ModifierHold {
    /// Called when the hold has lasted long enough to count.
    var onBegin: (() -> Void)?
    /// Called when you let go after a hold that began: ask the question.
    var onEnd: (() -> Void)?
    /// Called when another key was pressed during a hold that began: it was a shortcut, so drop it.
    var onCancel: (() -> Void)?

    /// How long both keys must be held before listening starts.
    static let holdDelay: TimeInterval = 0.3

    /// The modifier keys that must be held, and only those.
    private let keys: CGEventFlags

    init(keys: CGEventFlags = [.maskControl, .maskAlternate]) {
        self.keys = keys
    }

    /// What letting go means: more modifiers than ours now held is a different shortcut, not the end of the hold.
    static func isDifferentChord(_ now: CGEventFlags, keys: CGEventFlags) -> Bool {
        let watched: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
        let held = now.intersection(watched)
        return held != keys && held.isSuperset(of: keys)
    }

    /// The keys by name, for the log.
    private var name: String {
        [(CGEventFlags.maskControl, "Control"), (.maskAlternate, "Option"), (.maskCommand, "Command"), (.maskShift, "Shift")]
            .filter { keys.contains($0.0) }.map { $0.1 }.joined(separator: "-")
    }

    private var timer: Timer?
    private var downSince: Date?
    private var isShortcut = false
    private var isActive = false

    var isRunning: Bool { timer != nil }

    /// Checks ten times a second while no modifier key is down, thirty while one is: the fast rate
    /// is only needed to time a hold, and the slow one lets the processor sleep the rest of the day.
    static let idleInterval: TimeInterval = 0.1
    static let activeInterval: TimeInterval = 1.0 / 30.0
    private var interval: TimeInterval = 0

    func start() {
        guard timer == nil else { return }
        schedule(Self.idleInterval)
    }

    private func schedule(_ seconds: TimeInterval) {
        guard seconds != interval || timer == nil else { return }
        timer?.invalidate()
        interval = seconds
        let poll = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        poll.tolerance = seconds * 0.3
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if isActive { onCancel?() }
        reset()
    }

    private func reset() {
        downSince = nil
        isShortcut = false
        isActive = false
    }

    private func tick() {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let watched: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
        let held = flags.intersection(watched) == keys
        let wasIdle = interval == Self.idleInterval
        schedule(flags.intersection(watched).isEmpty ? Self.idleInterval : Self.activeInterval)

        guard held else {
            if isActive {
                if Self.isDifferentChord(flags, keys: keys) { onCancel?() } else { onEnd?() }
            }
            reset()
            return
        }

        let now = Date()
        // Noticed on a slow check: the keys went down up to one check ago, so count from the middle.
        if downSince == nil { downSince = wasIdle ? now.addingTimeInterval(-Self.idleInterval / 2) : now }
        let heldFor = now.timeIntervalSince(downSince ?? now)
        // Seconds since any key went down; less than the hold time means a key was pressed during the hold.
        let sinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)

        if isActive {
            if sinceKey < heldFor - Self.holdDelay {
                isActive = false
                isShortcut = true
                onCancel?()
            }
            return
        }
        guard !isShortcut else { return }
        if sinceKey < heldFor {
            isShortcut = true
            Log.info("keys", "Hold ignored: another key was pressed with it")
            return
        }
        if heldFor >= Self.holdDelay {
            isActive = true
            Log.info("keys", "Held \(name)")
            onBegin?()
        }
    }
}
