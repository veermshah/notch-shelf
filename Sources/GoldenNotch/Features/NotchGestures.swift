import AppKit

/// Follows one two-finger swipe and says which way it went, once.
struct SwipeReader {
    enum Direction: Equatable { case left, right, up, down }

    static let threshold: CGFloat = 32
    /// Some mice send scrolling without a beginning or an end; a pause this long starts a new swipe.
    static let pause: TimeInterval = 0.3

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var fired = false
    private var last: TimeInterval = 0

    /// `x` and `y` are how far the fingers moved: right and down are positive.
    mutating func add(x dx: CGFloat, y dy: CGFloat, began: Bool, at time: TimeInterval) -> Direction? {
        if began || time - last > Self.pause {
            x = 0
            y = 0
            fired = false
        }
        last = time
        x += dx
        y += dy
        guard !fired, max(abs(x), abs(y)) >= Self.threshold else { return nil }
        // A slanted swipe means nothing in particular, so it has to lean clearly one way.
        if abs(x) > abs(y) * 1.4 {
            fired = true
            return x < 0 ? .left : .right
        }
        if abs(y) > abs(x) * 1.4 {
            fired = true
            return y < 0 ? .up : .down
        }
        return nil
    }
}

/// Swipes with two fingers on the closed notch: sideways changes the song, down opens it.
final class NotchGestures {
    /// Whether the pointer is on the closed notch right now.
    var isOverNotch: (() -> Bool)?
    var onSwipe: ((SwipeReader.Direction) -> Void)?
    /// Fingers started moving on the closed notch, so it shouldn't open under them.
    var onTouch: (() -> Void)?

    private var monitors: [Any] = []
    private var reader = SwipeReader()

    func update() {
        let wanted = Prefs.notchGestures && !SnapshotMode.isActive
        if wanted, monitors.isEmpty {
            if let local = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
                self?.read(event)
                return event
            }) { monitors.append(local) }
            // At the very top of the screen macOS gives the swipe to the menu bar; it can still be seen from here.
            if let global = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
                self?.read(event)
            }) { monitors.append(global) }
        } else if !wanted {
            stop()
        }
    }

    func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
    }

    private func read(_ event: NSEvent) {
        guard event.momentumPhase.isEmpty, event.hasPreciseScrollingDeltas, isOverNotch?() == true else { return }
        onTouch?()
        // With natural scrolling the numbers follow the fingers; without it they are the other way round.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        if let direction = reader.add(x: event.scrollingDeltaX * sign, y: event.scrollingDeltaY * sign,
                                      began: event.phase.contains(.began), at: event.timestamp) {
            onSwipe?(direction)
        }
    }
}
