import AppKit
import Carbon.HIToolbox

/// GoldenNotch has no menu bar of its own (it's a menu bar style app), so the usual Edit menu that turns
/// Command-X, C, V, A and Z into cut, copy, paste, select all and undo isn't there, and text fields
/// ignore those keys. This puts them back for every text field in the app: the Settings window, onboarding,
/// and the fields inside the notch (Buddy, clipboard search).
extension Notification.Name {
    /// Escape pressed while a text field in the notch is being edited. Each field clears or cancels itself.
    static let notchFieldEscape = Notification.Name("GoldenNotchFieldEscape")
    /// Search opened something; the panel can close.
    static let notchDismiss = Notification.Name("GoldenNotchDismiss")
    /// Buddy is about to press keys, so the notch lets go of the keyboard.
    static let buddyNeedsKeyboard = Notification.Name("GoldenNotchBuddyNeedsKeyboard")
}

@MainActor
enum EditShortcuts {
    private static var monitor: Any?

    static func install() {
        NSApp.mainMenu = makeMainMenu()
        guard monitor == nil else { return }
        // The notch panel never makes the app frontmost, so a menu alone isn't enough there.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event) } ? nil : event
        }
    }

    /// Only acts while a text field or text view is being edited, so other Command shortcuts (like
    /// Command-V on the shelf) keep working.
    private static func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), !flags.contains(.control), !flags.contains(.option) else { return false }
        // Command-Q quits from any GoldenNotch window: the open notch, Settings or the clipboard window.
        if Int(event.keyCode) == kVK_ANSI_Q, !flags.contains(.shift), event.window != nil {
            NSApp.terminate(nil)
            return true
        }
        guard let window = event.window, window.firstResponder is NSTextView else { return false }
        let shift = flags.contains(.shift)
        let action: Selector
        switch Int(event.keyCode) {
        case kVK_ANSI_X where !shift: action = #selector(NSText.cut(_:))
        case kVK_ANSI_C where !shift: action = #selector(NSText.copy(_:))
        case kVK_ANSI_V where !shift: action = #selector(NSText.paste(_:))
        case kVK_ANSI_A where !shift: action = #selector(NSText.selectAll(_:))
        case kVK_ANSI_Z: action = shift ? Selector(("redo:")) : Selector(("undo:"))
        default: return false
        }
        return NSApp.sendAction(action, to: nil, from: window)
    }

    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "GoldenNotch")
        appMenu.addItem(withTitle: "Quit GoldenNotch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        return main
    }
}
