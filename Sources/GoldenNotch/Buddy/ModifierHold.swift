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

    private var timer: Timer?
    private var downSince: Date?
    private var isShortcut = false
    private var isActive = false

    var isRunning: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        let poll = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        poll.tolerance = 0.01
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

        guard held else {
            if isActive {
                if Self.isDifferentChord(flags, keys: keys) { onCancel?() } else { onEnd?() }
            }
            reset()
            return
        }

        let now = Date()
        if downSince == nil { downSince = now }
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
            Log.info("keys", "Held \(keys.contains(.maskCommand) ? "Control-Option-Command" : "Control-Option")")
            onBegin?()
        }
    }
}
