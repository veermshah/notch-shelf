import AppKit

/// Notices you using the mouse or keyboard while Buddy works, so it can get out of your way.
/// Buddy's own clicks and keys carry a mark and don't count.
@MainActor
final class Takeover {
    /// A knock on the desk moves the pointer a little; a hand moves it further.
    struct Meter {
        static let enough: CGFloat = 14
        private var travelled: CGFloat = 0
        private var last = Date.distantPast

        mutating func add(dx: CGFloat, dy: CGFloat, at now: Date) -> Bool {
            if now.timeIntervalSince(last) > 0.4 { travelled = 0 }
            last = now
            travelled += hypot(dx, dy)
            return travelled > Self.enough
        }
    }

    /// How long the Mac has to be left alone before Buddy carries on.
    static let rest: TimeInterval = 1.2

    private var monitors: [Any] = []
    private var meter = Meter()
    private(set) var lastUse = Date.distantPast
    private var jumped = Date.distantPast
    var onUse: (() -> Void)?

    func start() {
        guard monitors.isEmpty else { return }
        lastUse = .distantPast
        meter = Meter()
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.saw(event) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.saw(event) }
            return event
        }) { monitors.append(local) }
    }

    func stop() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
    }

    private var graceUntil = Date.distantPast

    /// Your answer to a question was a click, not a wish to take over, and so is moving away from the button.
    func forget() {
        lastUse = .distantPast
        graceUntil = Date().addingTimeInterval(2)
    }

    private func saw(_ event: NSEvent) {
        guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != ComputerInput.marker else { return }
        switch event.type {
        case .mouseMoved, .leftMouseDragged:
            // The first movement after Buddy put your pointer back can include that whole jump.
            let warp = ComputerInput.own.lastWarp
            if warp > jumped {
                jumped = warp
                return
            }
            guard Date() > graceUntil, meter.add(dx: event.deltaX, dy: event.deltaY, at: Date()) else { return }
        case .keyDown:
            // Escape stops Buddy altogether.
            if event.keyCode == 53 { return }
        default: break
        }
        lastUse = Date()
        onUse?()
    }
}
