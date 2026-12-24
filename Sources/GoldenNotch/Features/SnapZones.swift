import AppKit
import ApplicationServices
import SwiftUI

/// Drag a window up to the notch and a row of layouts drops out of it; let go over one and the window goes there.
/// Part of window snapping, so it uses the same Accessibility permission and is off until you turn it on.
@MainActor
final class SnapZones {
    nonisolated static let layouts: [WindowSnapper.Layout] = [.leftHalf, .rightHalf, .maximize, .leftThird, .middleThird, .rightThird, .leftTwoThirds, .rightTwoThirds]
    nonisolated static let tile = CGSize(width: 74, height: 50)
    nonisolated static let gap: CGFloat = 8
    nonisolated static let padding: CGFloat = 12
    /// How close to the notch a dragged window's pointer has to come before the layouts appear.
    nonisolated static let reach = CGSize(width: 190, height: 44)

    static var size: CGSize {
        let count = CGFloat(layouts.count)
        return CGSize(width: count * tile.width + (count - 1) * gap + padding * 2, height: tile.height + padding * 2)
    }

    final class State: ObservableObject {
        @Published var hovered: WindowSnapper.Layout?
        @Published var isOpen = false
    }

    var onPick: ((WindowSnapper.Layout) -> Void)?
    /// Whether GoldenNotch is on this display; the layouts only drop out of a notch you can see.
    var isShown: ((NSScreen) -> Bool)?
    private var monitors: [Any] = []
    private var panel: NSPanel?
    private let state = State()
    /// The window under the pointer when the button went down, and where it was.
    private var start: (window: AXUIElement, frame: CGRect)?
    /// The app didn't answer, or has no window: leave it alone until the next drag.
    private var gaveUp = false
    private var screen: NSScreen?

    func update() {
        let wanted = Prefs.snapEnabled && Prefs.snapZones && WindowSnapper.isTrusted && !SnapshotMode.isActive
        if wanted, monitors.isEmpty {
            // Watching the mouse in other apps needs no permission and changes nothing there.
            let watch: [(NSEvent.EventTypeMask, (SnapZones) -> Void)] = [
                (.leftMouseDown, { $0.pressed() }), (.leftMouseDragged, { $0.dragged() }), (.leftMouseUp, { $0.released() }),
            ]
            for (mask, action) in watch {
                if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
                    MainActor.assumeIsolated { if let self { action(self) } }
                }) { monitors.append(monitor) }
            }
        } else if !wanted, !monitors.isEmpty {
            for monitor in monitors { NSEvent.removeMonitor(monitor) }
            monitors = []
            hide()
        }
    }

    private func pressed() {
        start = nil
        gaveUp = false
        checked = .distantPast
    }

    private var checked = Date.distantPast

    private func dragged() {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) else { return }
        if state.isOpen {
            state.hovered = panel.flatMap { Self.layout(at: point, in: $0.frame) }
            // Moving well away puts the layouts back.
            if let panel, !panel.frame.insetBy(dx: -60, dy: -60).contains(point) { hide() }
            return
        }
        // Asking another app where its window is takes a moment: once when a drag starts, then only at the
        // notch, a few times a second at most.
        guard !gaveUp else { return }
        guard let start else {
            start = Self.frontWindow()
            gaveUp = start == nil
            return
        }
        guard Self.isNearNotch(point, screen: screen.frame, top: Self.top(of: screen)), Date().timeIntervalSince(checked) > 0.12,
              isShown?(screen) ?? true else { return }
        checked = Date()
        guard let now = Self.frame(of: start.window) else {
            gaveUp = true
            return
        }
        if Self.isMove(from: start.frame, to: now) { show(on: screen) }
    }

    private func released() {
        let picked = state.isOpen ? state.hovered : nil
        hide()
        start = nil
        guard let picked else { return }
        // The app finishes its own drag first; otherwise it puts the window back where it was let go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.onPick?(picked) }
    }

    // MARK: Telling a window drag from any other drag

    private static func frontWindow() -> (window: AXUIElement, frame: CGRect)? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // An app that is busy shouldn't hold up the notch.
        AXUIElementSetMessagingTimeout(element, 0.15)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let window = unsafeBitCast(focused, to: AXUIElement.self)
        // The limit belongs to each element, not to the app as a whole.
        AXUIElementSetMessagingTimeout(window, 0.15)
        return frame(of: window).map { (window, $0) }
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var frame = CGRect.zero
        AXValueGetValue(unsafeBitCast(position, to: AXValue.self), .cgPoint, &frame.origin)
        AXValueGetValue(unsafeBitCast(size, to: AXValue.self), .cgSize, &frame.size)
        return frame
    }

    /// The window went somewhere without changing size. A changed size is a resize, and neither is a drag inside it.
    nonisolated static func isMove(from old: CGRect, to new: CGRect) -> Bool {
        let moved = abs(old.minX - new.minX) > 4 || abs(old.minY - new.minY) > 4
        return moved && abs(old.width - new.width) < 2 && abs(old.height - new.height) < 2
    }

    /// `top` is how tall the menu bar or notch is. Below it are the title bars of windows that are only being
    /// moved sideways; with a menu bar that hides, the very edge of the screen counts.
    nonisolated static func isNearNotch(_ point: CGPoint, screen: CGRect, top: CGFloat) -> Bool {
        abs(point.x - screen.midX) <= reach.width && screen.maxY - point.y <= min(max(top, 8), reach.height)
    }

    private static func top(of screen: NSScreen) -> CGFloat {
        max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
    }

    /// The layout under the pointer. `frame` is the row of layouts, in the screen's coordinates.
    nonisolated static func layout(at point: CGPoint, in frame: CGRect) -> WindowSnapper.Layout? {
        guard frame.contains(point) else { return nil }
        let x = point.x - frame.minX - padding
        let index = Int((x / (tile.width + gap)).rounded(.down))
        guard x >= 0, layouts.indices.contains(index), x - CGFloat(index) * (tile.width + gap) <= tile.width else { return nil }
        return layouts[index]
    }

    // MARK: The row of layouts

    private func show(on screen: NSScreen) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        self.screen = screen
        let size = Self.size
        let top = Self.top(of: screen)
        panel.setFrame(NSRect(x: (screen.frame.midX - size.width / 2).rounded(), y: screen.frame.maxY - top - size.height - 6,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        withAnimation(Motion.spring(response: 0.34, dampingFraction: 0.76)) { state.isOpen = true }
        if Prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }

    private func hide() {
        guard state.isOpen else { return }
        withAnimation(Motion.spring(response: 0.26, dampingFraction: 0.9)) { state.isOpen = false }
        state.hovered = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, !self.state.isOpen else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = NSHostingView(rootView: SnapZonesView(state: state))
        return panel
    }

    static func preview(hovered: WindowSnapper.Layout) -> some View {
        let state = State()
        state.isOpen = true
        state.hovered = hovered
        return SnapZonesView(state: state)
    }
}

private struct SnapZonesView: View {
    @ObservedObject var state: SnapZones.State

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        HStack(spacing: SnapZones.gap) {
            ForEach(SnapZones.layouts, id: \.rawValue) { layout in
                tile(layout, lit: state.hovered == layout)
            }
        }
        .padding(SnapZones.padding)
        .background(shape.fill(Color.black))
        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .scaleEffect(state.isOpen || Motion.reduced ? 1 : 0.7, anchor: .top)
        .opacity(state.isOpen ? 1 : 0)
        .environment(\.colorScheme, .dark)
    }

    private func tile(_ layout: WindowSnapper.Layout, lit: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let inside = CGRect(x: 0, y: 0, width: SnapZones.tile.width - 10, height: SnapZones.tile.height - 10)
        let part = layout.rect(in: inside, gap: 2)
        return ZStack(alignment: .topLeading) {
            shape.fill(Color.white.opacity(lit ? 0.16 : 0.07))
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(lit ? Color(red: 1, green: 0.78, blue: 0.27) : Color.white.opacity(0.42))
                .frame(width: part.width, height: part.height)
                .offset(x: part.minX + 5, y: inside.height - part.maxY + 5)
        }
        .frame(width: SnapZones.tile.width, height: SnapZones.tile.height)
        .overlay(shape.strokeBorder(Color.white.opacity(lit ? 0.5 : 0), lineWidth: 1))
        .scaleEffect(lit && !Motion.reduced ? 1.06 : 1)
        .animation(Motion.spring(response: 0.22, dampingFraction: 0.7), value: lit)
    }
}
