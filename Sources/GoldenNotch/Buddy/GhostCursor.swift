import AppKit

/// Buddy's own pointer: a purple arrow that glides to wherever Buddy is about to click, so your
/// pointer can stay where you left it. macOS has only one real pointer, and a click has to happen
/// under it, so for the instant of each click the real one jumps there and straight back.
@MainActor
final class GhostCursor {
    static let shared = GhostCursor()

    private var panel: NSPanel?
    private static let size = CGSize(width: 30, height: 30)

    /// Where Buddy's pointer is, in the top-left-origin points Core Graphics events use.
    private(set) var point: CGPoint?

    /// The window's frame for a pointer whose tip is at `point` (Core Graphics, origin top left).
    static func frame(tipAt point: CGPoint, primaryHeight: CGFloat) -> CGRect {
        // The arrow's tip sits a few points in from the window's top left corner.
        CGRect(x: point.x - 5, y: primaryHeight - point.y - size.height + 4, width: size.width, height: size.height)
    }

    /// Glides to `target`, appearing at your pointer first if it isn't showing. Takes `duration` seconds.
    func glide(to target: CGPoint, duration: TimeInterval = 0.22) async {
        let height = ComputerInput.primaryHeight
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible {
            let start = point ?? CGEvent(source: nil)?.location ?? target
            panel.setFrame(Self.frame(tipAt: start, primaryHeight: height), display: false)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
        point = target
        let end = Self.frame(tipAt: target, primaryHeight: height)
        guard !Motion.reduced, duration > 0 else {
            panel.setFrame(end, display: true)
            return
        }
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = duration
        NSAnimationContext.current.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        panel.animator().setFrame(end, display: true)
        NSAnimationContext.endGrouping()
        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
    }

    func hide() {
        point = nil
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let config = NSImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        let image = NSImage(systemSymbolName: "cursorarrow", accessibilityDescription: "Buddy's pointer")?.withSymbolConfiguration(config)
        let view = NSImageView(frame: CGRect(origin: .zero, size: Self.size))
        view.image = image
        view.contentTintColor = NSColor(red: 0.70, green: 0.50, blue: 1.0, alpha: 1)
        view.imageScaling = .scaleNone
        view.imageAlignment = .alignTopLeft
        view.wantsLayer = true
        view.layer?.shadowColor = NSColor.black.cgColor
        view.layer?.shadowOpacity = 0.55
        view.layer?.shadowRadius = 2.5
        view.layer?.shadowOffset = CGSize(width: 0, height: -1)
        panel.contentView = view
        return panel
    }
}
