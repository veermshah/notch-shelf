import AppKit
import SwiftUI

/// Borderless, transparent panel that sits over the notch and above the menu bar.
final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
    }

    /// Whether the panel may have the keyboard. True only while it is open: clicking anything in it (or
    /// searching) gives it the keyboard, even though another app stays in front.
    var takesKeyboard = false

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }

    /// Hands the keyboard back to the app in front. macOS leaves it with a panel until the panel goes off
    /// screen, and the notch never does, so without this your typing and Command-V keep landing here
    /// after it closes. A tiny invisible panel takes the keyboard and leaves the screen in its place,
    /// so the notch itself never blinks.
    func giveUpKeyboard() {
        takesKeyboard = false
        guard isKeyWindow else { return }
        makeFirstResponder(nil)
        let stand = KeyboardStandIn(at: frame.origin)
        stand.makeKeyAndOrderFront(nil)
        stand.orderOut(nil)
        if isKeyWindow {
            orderOut(nil)
            orderFrontRegardless()
        }
    }
}

/// See `NotchPanel.giveUpKeyboard()`.
private final class KeyboardStandIn: NSPanel {
    init(at origin: NSPoint) {
        super.init(contentRect: NSRect(origin: origin, size: NSSize(width: 1, height: 1)),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        alphaValue = 0
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Lets clicks and drags work on the first click, even though the app is never frontmost.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
