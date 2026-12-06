import AppKit
import SwiftUI

/// Shake a file while dragging it and a small square opens beside the pointer. Drop the file on it
/// and the square holds it, staying on screen across apps and spaces, until you drag the files out
/// to where they belong; then it goes away. The files themselves are never moved or copied by it.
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
        // Already holding files: it stays where it is, ready for more.
        if state.phase == .holding, panel?.isVisible == true { return }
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
        state.files = []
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
        let view = DropSquareView(
            state: state,
            onDrop: { [weak self] urls in self?.dropped(urls) },
            onDraggedOut: { [weak self] in self?.draggedOut() },
            onClose: { [weak self] in self?.release() },
            onShelve: { [weak self] in
                guard let self else { return }
                self.shelf.add(urls: self.state.files)
                self.release()
            }
        )
        panel.contentView = FirstMouseHostingView(rootView: view)
        return panel
    }

    private func dropped(_ urls: [URL]) {
        let known = Set(state.files.map(\.path))
        var added: [URL] = []
        for url in urls.map(\.standardizedFileURL) where !known.contains(url.path) && !added.contains(url) {
            added.append(url)
        }
        guard !added.isEmpty || !state.files.isEmpty else { return }
        hideWork?.cancel()
        hideWork = nil
        withAnimation(Motion.spring(response: 0.3, dampingFraction: 0.7)) {
            state.files.append(contentsOf: added)
            state.phase = .holding
        }
        if !added.isEmpty {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            Log.info("shelf", "Drop square is holding \(state.files.count) item(s)")
        }
    }

    /// The held files were dropped somewhere else: the square has done its job.
    private func draggedOut() {
        Log.info("shelf", "Drop square emptied by a drag")
        release()
    }

    private func release() {
        hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, !self.state.isShowing else { return }
            self.state.files = []
            self.state.phase = .waiting
        }
    }

    private func scheduleHide(after seconds: TimeInterval) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Holding files: it stays until they are dragged out.
            guard self.state.phase == .waiting else { return }
            // Still hovering with a file: wait for the drop.
            if self.state.isTargeted {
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
    enum Phase { case waiting, holding }
    @Published var phase = Phase.waiting
    @Published var isTargeted = false
    @Published var isShowing = false
    @Published var files: [URL] = []

    /// "report.pdf" for one file, "3 files" for more.
    static func caption(for files: [URL]) -> String {
        files.count == 1 ? files[0].lastPathComponent : "\(files.count) files"
    }
}

private struct DropSquareView: View {
    @ObservedObject var state: DropSquareState
    var onDrop: ([URL]) -> Void
    var onDraggedOut: () -> Void
    var onClose: () -> Void
    var onShelve: () -> Void
    @State private var hovering = false

    var body: some View {
        let holding = state.phase == .holding && !state.files.isEmpty
        ZStack {
            if holding {
                held
            } else {
                VStack(spacing: 7) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(Color.white)
                        .scaleEffect(state.isTargeted ? 1.14 : 1)
                    Text("Drop here")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.9))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    state.isTargeted ? Color.white.opacity(0.85) : Color.white.opacity(0.22),
                    style: StrokeStyle(lineWidth: state.isTargeted ? 2 : 1.5, dash: holding ? [] : [6, 5])
                )
        )
        .overlay { if holding { DropSquareDragSource(state: state, onDraggedOut: onDraggedOut, onClose: onClose, onShelve: onShelve) } }
        .overlay(alignment: .topLeading) {
            if holding, hovering {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color.white.opacity(0.22)))
                }
                .buttonStyle(.plain)
                .padding(8)
                .help("Let go of these files. They stay where they are.")
                .transition(.opacity)
            }
        }
        .padding(10)
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .scaleEffect(state.isShowing ? (state.isTargeted ? 1.04 : 1) : 0.6)
        .opacity(state.isShowing ? 1 : 0)
        .animation(Motion.spring(response: 0.28, dampingFraction: 0.7), value: state.isTargeted)
        .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { hovering = inside } }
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
        .accessibilityLabel(holding ? "Holding \(DropSquareState.caption(for: state.files)). Drag them out to where they belong." : "Drop files here to hold them")
    }

    /// The held files: the top file's icon over a hint of the ones beneath, and what they are.
    private var held: some View {
        VStack(spacing: 5) {
            ZStack {
                ForEach(Array(state.files.prefix(3).enumerated().reversed()), id: \.offset) { index, url in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 46, height: 46)
                        .rotationEffect(.degrees(Double(index) * 7))
                        .offset(x: CGFloat(index) * 4, y: CGFloat(index) * -1)
                        .opacity(index == 0 ? 1 : 0.75)
                }
            }
            .frame(height: 50)
            Text(DropSquareState.caption(for: state.files))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 10)
        }
    }
}

/// Dragging from the square carries every held file. Once they land somewhere else, the square is done.
private struct DropSquareDragSource: NSViewRepresentable {
    let state: DropSquareState
    var onDraggedOut: () -> Void
    var onClose: () -> Void
    var onShelve: () -> Void

    func makeNSView(context: Context) -> SourceView {
        let view = SourceView()
        update(view)
        return view
    }

    func updateNSView(_ view: SourceView, context: Context) { update(view) }

    private func update(_ view: SourceView) {
        view.state = state
        view.onDraggedOut = onDraggedOut
        view.onClose = onClose
        view.onShelve = onShelve
    }

    final class SourceView: NSView, NSDraggingSource {
        var state: DropSquareState?
        var onDraggedOut: (() -> Void)?
        var onClose: (() -> Void)?
        var onShelve: (() -> Void)?
        private var downEvent: NSEvent?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        // The close button in the corner sits above this view and must keep its clicks.
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let superview else { return super.hitTest(point) }
            let local = convert(point, from: superview)
            if local.x < 34, (isFlipped ? local.y : bounds.height - local.y) < 34 { return nil }
            return super.hitTest(point)
        }

        override func mouseDown(with event: NSEvent) { downEvent = event }
        override func mouseUp(with event: NSEvent) { downEvent = nil }

        override func mouseDragged(with event: NSEvent) {
            guard let down = downEvent, let files = state?.files, !files.isEmpty else { return }
            guard hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y) > 3 else { return }
            downEvent = nil
            let start = convert(down.locationInWindow, from: nil)
            let items = files.enumerated().map { index, url -> NSDraggingItem in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                let offset = CGFloat(min(index, 6)) * 5
                item.setDraggingFrame(NSRect(x: start.x - 28 + offset, y: start.y - 28 - offset, width: 56, height: 56),
                                      contents: NSWorkspace.shared.icon(forFile: url.path))
                return item
            }
            beginDraggingSession(with: items, event: event, source: self).draggingFormation = .stack
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            [.copy, .move, .link, .generic]
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            // Dropped nowhere, or back on the square itself: keep holding.
            guard !operation.isEmpty, window.map({ !$0.frame.contains(screenPoint) }) ?? true else { return }
            onDraggedOut?()
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = NSMenu()
            for (title, selector) in [("Put on Shelf", #selector(shelve)), ("Show in Finder", #selector(reveal)), ("Let Go", #selector(letGo))] {
                let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
                item.target = self
                menu.addItem(item)
            }
            return menu
        }

        @objc private func shelve() { onShelve?() }
        @objc private func letGo() { onClose?() }
        @objc private func reveal() {
            if let files = state?.files, !files.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(files) }
        }
    }
}
