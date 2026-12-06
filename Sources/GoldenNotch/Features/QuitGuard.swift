import AppKit
import Carbon.HIToolbox

/// Hold Command-Q to quit: a quick tap of Command-Q does nothing, so a slip of the finger doesn't close
/// an app. Off until you turn it on; needs Accessibility. Only Command-Q is ever held back, and only
/// for the moment it takes to see whether you are holding it.
final class QuitGuard {
    static let shared = QuitGuard()
    static let holdTime: TimeInterval = 0.5

    enum Verdict: Equatable { case pass, swallow, quit }

    /// What to do with a Command-Q key-down: the first press starts the wait, repeats while held
    /// count toward it, and one quit goes through once it has been held long enough.
    static func decide(isRepeat: Bool, heldFor: TimeInterval?, alreadyQuit: Bool, holdTime: TimeInterval = QuitGuard.holdTime) -> Verdict {
        guard isRepeat, let heldFor else { return .swallow }
        if alreadyQuit { return .swallow }
        return heldFor >= holdTime ? .quit : .swallow
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var pressedAt: Date?
    private var didQuit = false

    func update() {
        let wanted = Prefs.quitGuard && AXIsProcessTrusted()
        if wanted, tap == nil { start() } else if !wanted, tap != nil { stop() }
    }

    private func start() {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let guardian = Unmanaged<QuitGuard>.fromOpaque(refcon).takeUnretainedValue()
            return guardian.handle(type: type, event: event)
        }
        guard let created = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                              eventsOfInterest: CGEventMask(mask), callback: callback,
                                              userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Log.warn("quitguard", "Couldn't watch for Command-Q")
            return
        }
        tap = created
        let loop = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        source = loop
        CFRunLoopAddSource(CFRunLoopGetMain(), loop, .commonModes)
        CGEvent.tapEnable(tap: created, enable: true)
        Log.info("quitguard", "Hold Command-Q to quit is on")
    }

    private func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        pressedAt = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS switches a slow tap off; switch it back on rather than leave the guard silently dead.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let isQ = event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_Q)
        guard isQ else { return Unmanaged.passUnretained(event) }
        if type == .keyUp {
            if pressedAt != nil, !didQuit { QuickTools.note("Hold ⌘Q to quit", symbol: "hand.raised") }
            pressedAt = nil
            didQuit = false
            return Unmanaged.passUnretained(event)
        }
        // Only plain Command-Q; our own released quit (marked) and other combinations go straight through.
        let flags = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        guard flags == .maskCommand, event.getIntegerValueField(.eventSourceUserData) != ComputerInput.marker else {
            return Unmanaged.passUnretained(event)
        }
        // GoldenNotch's own windows quit as usual.
        if NSWorkspace.shared.frontmostApplication == NSRunningApplication.current { return Unmanaged.passUnretained(event) }
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if !isRepeat {
            pressedAt = Date()
            didQuit = false
        }
        switch Self.decide(isRepeat: isRepeat, heldFor: pressedAt.map { Date().timeIntervalSince($0) }, alreadyQuit: didQuit) {
        case .pass:
            return Unmanaged.passUnretained(event)
        case .swallow:
            return nil
        case .quit:
            didQuit = true
            event.setIntegerValueField(.keyboardEventAutorepeat, value: 0)
            return Unmanaged.passUnretained(event)
        }
    }
}
