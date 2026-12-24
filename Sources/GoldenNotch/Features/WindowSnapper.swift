import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Snaps the front window into place with Control-Option shortcuts.
/// Uses the Accessibility API, so macOS asks for Accessibility permission the first time.
/// Off until you turn it on.
@MainActor
final class WindowSnapper: NSObject {
    enum Layout: UInt32, CaseIterable {
        case leftHalf = 20
        case rightHalf
        case maximize
        case center
        case leftThird
        case middleThird
        case rightThird
        case leftTwoThirds
        case rightTwoThirds

        var keyCode: Int {
            switch self {
            case .leftHalf: return kVK_LeftArrow
            case .rightHalf: return kVK_RightArrow
            case .maximize: return kVK_UpArrow
            case .center: return kVK_DownArrow
            case .leftThird: return kVK_ANSI_D
            case .middleThird: return kVK_ANSI_F
            case .rightThird: return kVK_ANSI_G
            case .leftTwoThirds: return kVK_ANSI_E
            case .rightTwoThirds: return kVK_ANSI_T
            }
        }

        var title: String {
            switch self {
            case .leftHalf: return "Left half"
            case .rightHalf: return "Right half"
            case .maximize: return "Full screen"
            case .center: return "Center"
            case .leftThird: return "Left third"
            case .middleThird: return "Middle third"
            case .rightThird: return "Right third"
            case .leftTwoThirds: return "Left two thirds"
            case .rightTwoThirds: return "Right two thirds"
            }
        }

        /// How Buddy's window tool calls it.
        var name: String { title.lowercased().replacingOccurrences(of: " ", with: "_") }

        var key: String {
            switch self {
            case .leftHalf: return "←"
            case .rightHalf: return "→"
            case .maximize: return "↑"
            case .center: return "↓"
            case .leftThird: return "D"
            case .middleThird: return "F"
            case .rightThird: return "G"
            case .leftTwoThirds: return "E"
            case .rightTwoThirds: return "T"
            }
        }

        /// The target rectangle inside a screen's visible area (bottom-left origin).
        func rect(in area: CGRect, gap: CGFloat) -> CGRect {
            let third = area.width / 3
            var rect: CGRect
            switch self {
            case .leftHalf: rect = CGRect(x: area.minX, y: area.minY, width: area.width / 2, height: area.height)
            case .rightHalf: rect = CGRect(x: area.midX, y: area.minY, width: area.width / 2, height: area.height)
            case .maximize: rect = area
            case .center:
                let size = CGSize(width: area.width * 0.66, height: area.height * 0.8)
                rect = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
            case .leftThird: rect = CGRect(x: area.minX, y: area.minY, width: third, height: area.height)
            case .middleThird: rect = CGRect(x: area.minX + third, y: area.minY, width: third, height: area.height)
            case .rightThird: rect = CGRect(x: area.minX + third * 2, y: area.minY, width: third, height: area.height)
            case .leftTwoThirds: rect = CGRect(x: area.minX, y: area.minY, width: third * 2, height: area.height)
            case .rightTwoThirds: rect = CGRect(x: area.minX + third, y: area.minY, width: third * 2, height: area.height)
            }
            return gap > 0 ? rect.insetBy(dx: gap / 2, dy: gap / 2) : rect
        }
    }

    var onSnap: ((Layout) -> Void)?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the macOS prompt that sends you to System Settings to allow Accessibility.
    static func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Command-Left and Command-Right, the way the Windows key works on a PC. Optional, because those
    /// keys otherwise jump to the start and end of a line of text.
    static let commandArrowIDs: [UInt32: Layout] = [40: .leftHalf, 41: .rightHalf]

    func updateHotKeys() {
        for (id, layout) in Self.commandArrowIDs {
            if Prefs.snapEnabled, Prefs.snapCommandArrows {
                HotKeyCenter.shared.register(id: id, keyCode: UInt32(layout.keyCode), modifiers: UInt32(cmdKey))
            } else {
                HotKeyCenter.shared.unregister(id: id)
            }
        }
        for layout in Layout.allCases {
            if Prefs.snapEnabled {
                HotKeyCenter.shared.register(id: layout.rawValue, keyCode: UInt32(layout.keyCode), modifiers: UInt32(controlKey | optionKey))
            } else {
                HotKeyCenter.shared.unregister(id: layout.rawValue)
            }
        }
    }

    @objc private func hotKeyPressed(_ note: Notification) {
        guard let id = note.userInfo?["id"] as? UInt32, let layout = Self.commandArrowIDs[id] ?? Layout(rawValue: id) else { return }
        snap(layout)
    }

    func snap(_ layout: Layout) {
        guard Self.isTrusted else {
            Self.requestAccess()
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        if Self.place(layout, app: app) { onSnap?(layout) }
    }

    /// Moves the app's focused window into place. False when it has none or it can't be moved.
    @discardableResult
    static func place(_ layout: Layout, app: NSRunningApplication) -> Bool {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let window = unsafeBitCast(focused, to: AXUIElement.self)

        guard let primary = NSScreen.screens.first else { return false }
        let screen = screenContaining(window: window, primary: primary) ?? NSScreen.main ?? primary
        let target = layout.rect(in: screen.visibleFrame, gap: CGFloat(Prefs.snapGap))

        // Accessibility uses a top-left origin measured from the top of the main screen.
        var origin = CGPoint(x: target.minX, y: primary.frame.maxY - target.maxY)
        var size = target.size
        guard let positionValue = AXValueCreate(.cgPoint, &origin),
              let sizeValue = AXValueCreate(.cgSize, &size) else { return false }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue) == .success
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        return moved
    }

    private static func screenContaining(window: AXUIElement, primary: NSScreen) -> NSScreen? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef, let sizeRef,
              CFGetTypeID(positionRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(unsafeBitCast(positionRef, to: AXValue.self), .cgPoint, &position)
        AXValueGetValue(unsafeBitCast(sizeRef, to: AXValue.self), .cgSize, &size)
        let center = CGPoint(x: position.x + size.width / 2, y: primary.frame.maxY - (position.y + size.height / 2))
        return NSScreen.screens.first { $0.frame.contains(center) }
    }
}
