import AppKit
import SwiftUI

/// Shake a file while dragging it and a small square opens beside the pointer: drop the file on it
/// and it goes on the shelf. Saves the trip up to the notch.
final class DropSquareController {
    private var panel: NSPanel?
    private let state = DropSquareState()
    private let shelf: ShelfStore
    private var hideWork: DispatchWorkItem?
    private var mouseUpMonitor: Any?
    static let side: CGFloat = 132

    init(shelf: ShelfStore) {
        self.shelf = shelf
    }

    /// Opens the square next to the pointer, kept on screen.
    func show() {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let side = Self.side
        // Up and to the right of the pointer, so the dragged file's icon doesn't cover it.
        var origin = CGPoint(x: pointer.x + 36, y: pointer.y + 12)
        if origin.x + side > visible.maxX - 8 { origin.x = pointer.x - 36 - side }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - side - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - side - 8)

        let panel = self.panel ?? makePanel()
        self.panel = panel
        state.phase = .waiting
        state.count = 0
        panel.setFrame(NSRect(origin: origin, size: CGSize(width: side, height: side)), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.reduced ? 0 : 0.16
            panel.animator().alphaValue = 1
        }
        withAnimation(Motion.spring(response: 0.34, dampingFraction: 0.72)) { state.isShowing = true }
        Log.info("shelf", "Drop square opened")

        // Letting go anywhere else puts it away.
        if mouseUpMonitor == nil {
            mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    guard let self, self.state.phase == .waiting else { return }
                    self.hide()
                }
            }
        }
        scheduleHide(after: 8)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.sharingType = Prefs.hideFromCapture ? .none : .readOnly
        let view = DropSquareView(state: state) { [weak self] urls in self?.dropped(urls) }
        panel.contentView = FirstMouseHostingView(rootView: view)
        return panel
    }

    private func dropped(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        shelf.add(urls: urls)
        state.count = urls.count
        withAnimation(Motion.spring(response: 0.3, dampingFraction: 0.7)) { state.phase = .caught }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        Log.info("shelf", "Drop square caught \(urls.count) item(s)")
        scheduleHide(after: 1.1)
    }

    private func scheduleHide(after seconds: TimeInterval) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Still hovering with a file: wait for the drop.
            if self.state.isTargeted, self.state.phase == .waiting {
                self.scheduleHide(after: 2)
                return
            }
            self.hide()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        hideWork = nil
        if let mouseUpMonitor { NSEvent.removeMonitor(mouseUpMonitor) }
        mouseUpMonitor = nil
        guard let panel, panel.isVisible else { return }
        withAnimation(.easeIn(duration: 0.14)) { state.isShowing = false }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Motion.reduced ? 0 : 0.16
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // A new shake may have reopened it meanwhile.
            guard let self, !self.state.isShowing else { return }
            panel.orderOut(nil)
        })
    }
}

final class DropSquareState: ObservableObject {
    enum Phase { case waiting, caught }
    @Published var phase = Phase.waiting
    @Published var isTargeted = false
    @Published var isShowing = false
    @Published var count = 0
}

private struct DropSquareView: View {
    @ObservedObject var state: DropSquareState
    var onDrop: ([URL]) -> Void

    var body: some View {
        let caught = state.phase == .caught
        VStack(spacing: 7) {
            Image(systemName: caught ? "checkmark.circle.fill" : "tray.and.arrow.down.fill")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(caught ? ActivityTint.good.color() : Color.white)
                .scaleEffect(state.isTargeted && !caught ? 1.14 : 1)
            Text(caught ? (state.count == 1 ? "On the shelf" : "\(state.count) on the shelf") : "Drop to shelf")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    state.isTargeted && !caught ? Color.white.opacity(0.85) : Color.white.opacity(0.22),
                    style: StrokeStyle(lineWidth: state.isTargeted ? 2 : 1.5, dash: caught ? [] : [6, 5])
                )
        )
        .padding(10)
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .scaleEffect(state.isShowing ? (state.isTargeted ? 1.04 : 1) : 0.6)
        .opacity(state.isShowing ? 1 : 0)
        .animation(Motion.spring(response: 0.28, dampingFraction: 0.7), value: state.isTargeted)
        .onDrop(of: [.fileURL], isTargeted: $state.isTargeted) { providers in
            let group = DispatchGroup()
            var urls: [URL] = []
            let lock = NSLock()
            for provider in providers {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.isFileURL {
                        lock.lock()
                        urls.append(url)
                        lock.unlock()
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) { onDrop(urls) }
            return true
        }
        .accessibilityLabel("Drop files here to put them on the shelf")
    }
}
