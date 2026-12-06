import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Circle to search: hold Control, Option and Command for a moment, draw around anything on screen,
/// and Buddy explains it.
/// Only the area you circled is captured, and only after you let go. Needs Buddy and Screen Recording.
@MainActor
final class CircleSearchController: NSObject {
    static let hotKeyID: UInt32 = 3

    private let buddy: BuddyController
    private var window: NSWindow?
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private let hold = ModifierHold(keys: [.maskControl, .maskAlternate, .maskCommand])

    init(buddy: BuddyController) {
        self.buddy = buddy
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
        updateHotKey()
    }

    func updateHotKey() {
        // Earlier versions used Control-Option-S; make sure that one is gone.
        HotKeyCenter.shared.unregister(id: Self.hotKeyID)
        hold.onBegin = { [weak self] in self?.begin() }
        if Prefs.buddyEnabled && Prefs.circleSearch, !SnapshotMode.isActive { hold.start() } else { hold.stop() }
    }

    @objc private func hotKeyPressed(_ note: Notification) {
        guard (note.userInfo?["id"] as? UInt32) == Self.hotKeyID else { return }
        begin()
    }

    func begin() {
        guard window == nil else { return }
        guard #available(macOS 14.0, *) else {
            buddy.showNotice("Circle to search needs macOS 14 Sonoma or later.")
            return
        }
        guard ScreenAccess.allowed() else {
            buddy.showNotice("Circle to search needs to see the screen: \(ScreenAccess.howToAllow).")
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        let displayID = CGDirectDisplayID(number.uint32Value)
        let frame = screen.frame
        let scale = screen.backingScaleFactor

        previousApp = NSWorkspace.shared.frontmostApplication
        let overlay = KeyableWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        overlay.level = .screenSaver
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.isReleasedWhenClosed = false
        overlay.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = LassoView(
            onFinish: { [weak self] rect in self?.finish(rect: rect, displayID: displayID, scale: scale) },
            onCancel: { [weak self] in self?.close() }
        )
        overlay.contentView = NSHostingView(rootView: view)
        overlay.setFrame(frame, display: true)
        NSApp.activate(ignoringOtherApps: true)
        overlay.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.push()
        window = overlay

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                self?.close()
                return nil
            }
            return event
        }
    }

    private func finish(rect: CGRect, displayID: CGDirectDisplayID, scale: CGFloat) {
        close()
        guard rect.width >= 12, rect.height >= 12 else { return }
        guard #available(macOS 14.0, *) else { return }
        let longest = max(rect.width, rect.height) * scale
        let factor = min(scale, scale * 1568 / longest)
        let pixelSize = CGSize(width: (rect.width * factor).rounded(), height: (rect.height * factor).rounded())
        let buddy = self.buddy
        Task { @MainActor in
            guard let image = try? await ScreenCapture.capture(displayID: displayID, size: pixelSize, sourceRect: rect),
                  let data = ScreenCapture.jpegData(image, quality: 0.85) else {
                buddy.showNotice("Couldn't capture that area.")
                return
            }
            buddy.ask("What is this? Explain what I circled and anything useful to know about it.", attachedImage: data)
        }
    }

    private func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if window != nil { NSCursor.pop() }
        window?.orderOut(nil)
        window = nil
        previousApp?.activate(options: [])
        previousApp = nil
    }
}

private final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// Dims the screen and draws a glowing line wherever you drag. Reports the bounding box (top-left origin).
private struct LassoView: View {
    var onFinish: (CGRect) -> Void
    var onCancel: () -> Void

    @State private var points: [CGPoint] = []
    @State private var appeared = false

    var body: some View {
        ZStack {
            Color.black.opacity(appeared ? 0.28 : 0)
                .animation(.easeOut(duration: 0.2), value: appeared)

            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
            }
            .stroke(
                LinearGradient(colors: [.purple, .pink, .orange], startPoint: .leading, endPoint: .trailing),
                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
            )
            .shadow(color: .purple.opacity(0.8), radius: 10)

            VStack {
                Text(points.isEmpty ? "Circle anything to ask Buddy about it. Esc cancels." : "Let go to ask")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(.black.opacity(0.7)))
                    .padding(.top, 60)
                Spacer()
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in points.append(value.location) }
                .onEnded { _ in
                    let xs = points.map(\.x)
                    let ys = points.map(\.y)
                    guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
                        onCancel()
                        return
                    }
                    onFinish(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -8, dy: -8))
                }
        )
        .onAppear { appeared = true }
        .ignoresSafeArea()
    }
}
