import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Pastes a history item into the app you were using: puts it on the clipboard, closes whatever part
/// of GoldenNotch you clicked, waits until that app has the keyboard back, then presses Command-V.
/// Without Accessibility access it can't press keys, so it copies and says so.
@MainActor
enum ClipboardPaster {
    /// How long to wait for the other app to get the keyboard before giving up and only copying.
    nonisolated static let longestWait: TimeInterval = 1.2

    static func paste(_ entry: ClipboardHistory.Entry, plain: Bool, clipboard: ClipboardHistory, model: NotchViewModel) {
        paste(entry, plain: plain, clipboard: clipboard, close: { model.requestCollapse?() })
    }

    /// `target` is the app to paste into; nil means whichever is in front.
    static func paste(_ entry: ClipboardHistory.Entry, plain: Bool, clipboard: ClipboardHistory,
                      target: NSRunningApplication? = nil, close: () -> Void) {
        clipboard.copy(entry, plainText: plain)
        close()
        guard isAllowed else {
            explainAccess()
            return
        }
        pressPaste(into: target) { pasted in
            if !pasted { QuickTools.note("Copied", symbol: "doc.on.clipboard", detail: "Press ⌘V to paste it") }
        }
    }

    // MARK: Accessibility

    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// The macOS prompt the first time, then straight to the list in System Settings: macOS shows its
    /// prompt only once per app.
    static func openAccessSettings() {
        WindowSnapper.requestAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private static var askedThisLaunch = false

    /// The item is on the clipboard but nothing was typed: say why, and offer the fix once per launch.
    private static func explainAccess() {
        QuickTools.note("Copied", symbol: "doc.on.clipboard", detail: "Press ⌘V to paste. Allow Accessibility and one click does it.")
        guard !askedThisLaunch else { return }
        askedThisLaunch = true
        WindowSnapper.requestAccess()
    }

    // MARK: Pressing Command-V

    enum Step: Equatable { case wait, press, giveUp }

    /// Whether it's time to press the keys. Kept apart from the system calls so it can be tested.
    /// - `holding`: a GoldenNotch panel still has the keyboard, so the paste would land in it.
    /// - `inFront`: the app being pasted into is the active one.
    /// - `modifiersDown`: Shift, Control or Option is still held, which would turn ⌘V into another shortcut.
    nonisolated static func step(elapsed: TimeInterval, holding: Bool, inFront: Bool, modifiersDown: Bool) -> Step {
        // The other app needs a moment to notice it has the keyboard again.
        if elapsed < 0.05 { return .wait }
        if !holding, inFront {
            if !modifiersDown || elapsed >= longestWait { return .press }
            return .wait
        }
        return elapsed >= longestWait ? .giveUp : .wait
    }

    /// Presses Command-V once the app being pasted into has the keyboard. `done` says whether it was pressed.
    static func pressPaste(into target: NSRunningApplication? = nil, done: ((Bool) -> Void)? = nil) {
        let app = target.flatMap { $0.isTerminated ? nil : $0 }
        if let app, !isFront(app) { bringForward(app) }
        attempt(started: Date(), app: app, done: done)
    }

    /// What the last paste did, for the end-to-end tests.
    private(set) static var lastOutcome = "nothing yet"

    private static func attempt(started: Date, app: NSRunningApplication?, done: ((Bool) -> Void)?) {
        let held = CGEventSource.flagsState(.combinedSessionState).intersection([.maskShift, .maskControl, .maskAlternate])
        switch step(elapsed: Date().timeIntervalSince(started), holding: panelHasKeyboard,
                    inFront: app.map(isFront) ?? true, modifiersDown: !held.isEmpty) {
        case .wait:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                MainActor.assumeIsolated { attempt(started: started, app: app, done: done) }
            }
        case .press:
            pressCommandV()
            lastOutcome = String(format: "pressed after %.2f s", Date().timeIntervalSince(started))
            done?(true)
        case .giveUp:
            lastOutcome = "gave up: \(panelHasKeyboard ? "a GoldenNotch window kept the keyboard" : "the app didn't come forward")"
            Log.warn("clipboard", "Paste \(lastOutcome)")
            done?(false)
        }
    }

    /// The notch and the clipboard window can have the keyboard while another app is in front.
    static var panelHasKeyboard: Bool {
        NSApp.windows.contains { $0.isKeyWindow && $0.styleMask.contains(.nonactivatingPanel) }
    }

    /// You're writing something in the notch, not just clicking in it.
    static var panelIsTyping: Bool {
        NSApp.windows.contains { $0.isKeyWindow && $0.styleMask.contains(.nonactivatingPanel) && $0.firstResponder is NSTextView }
    }

    private static func isFront(_ app: NSRunningApplication) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    private static func bringForward(_ app: NSRunningApplication) {
        if #available(macOS 14.0, *) {
            NSApp.yieldActivation(to: app)
            app.activate()
        } else {
            app.activate(options: .activateIgnoringOtherApps)
        }
    }

    /// Command goes down, V is pressed, and Command comes up again, as on a keyboard. Sending only V "with
    /// Command held" pastes too, but macOS then believes Command is still down: the next click on an item
    /// counted as a Command-click, which copies instead of pasting.
    static func pressCommandV() {
        let source = CGEventSource(stateID: .hidSystemState)
        let v = pasteKeyCode()
        // Command, as the left Command key (NX_DEVICELCMDKEYMASK): some remote desktop and virtual
        // machine apps look for the side.
        let held = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x8)
        let command = CGKeyCode(kVK_Command)
        for (key, down, flags) in [(command, true, held), (v, true, held), (v, false, held), (command, false, [])] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: ComputerInput.marker)
            event.post(tap: .cghidEventTap)
        }
    }

    /// The key that types "v" with Command held on the current keyboard layout. It's the V key on QWERTY
    /// (and on "Dvorak - QWERTY ⌘"), but the period key on Dvorak.
    static func pasteKeyCode() -> CGKeyCode {
        let fallback = CGKeyCode(kVK_ANSI_V)
        guard let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return keyCode(typing: "v", in: data) ?? fallback
    }

    /// Looks for the key that types `character` with Command held in a "uchr" keyboard layout.
    nonisolated static func keyCode(typing character: String, in layout: Data) -> CGKeyCode? {
        let commandState = UInt32((cmdKey >> 8) & 0xFF)
        return layout.withUnsafeBytes { raw -> CGKeyCode? in
            guard let keyboard = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            // The usual place first, so a layout that types it in two places keeps the V key.
            for code in [UInt16(kVK_ANSI_V)] + (0..<UInt16(kVK_ANSI_KeypadDecimal)) {
                var dead: UInt32 = 0
                var length = 0
                var typed = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(keyboard, code, UInt16(kUCKeyActionDown), commandState, UInt32(LMGetKbdType()),
                                            OptionBits(1 << kUCKeyTranslateNoDeadKeysBit), &dead, typed.count, &length, &typed)
                guard status == noErr, length > 0 else { continue }
                if String(utf16CodeUnits: typed, count: length).lowercased() == character { return CGKeyCode(code) }
            }
            return nil
        }
    }
}
