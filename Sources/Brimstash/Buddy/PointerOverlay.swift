import AppKit
import SwiftUI

/// Draws a cursor that flies from your pointer to the spot Claude pointed at, with a short label.
/// The overlay ignores clicks and disappears after a few seconds.
@MainActor
final class PointerOverlay: NSObject {
    private var window: NSWindow?

    /// With `persistent`, it stays until hidden (a walkthrough step); otherwise it fades after 6 seconds.
    func show(at target: CGPoint, label: String, screenFrame: CGRect, from start: CGPoint, persistent: Bool = false) {
        hide()
        let window = NSWindow(contentRect: screenFrame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        // SwiftUI measures from the top left of the window.
        func local(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
        }
        let clampedStart = CGPoint(
            x: min(max(start.x, screenFrame.minX), screenFrame.maxX),
            y: min(max(start.y, screenFrame.minY), screenFrame.maxY)
        )
        let view = PointerView(start: local(clampedStart), end: local(target), label: label)
        window.contentView = NSHostingView(rootView: view)
        window.setFrame(screenFrame, display: true)
        window.orderFrontRegardless()
        self.window = window

        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideNow), object: nil)
        if !persistent { perform(#selector(hideNow), with: nil, afterDelay: 6) }
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }

    @objc private func hideNow() {
        hide()
    }
}

private struct PointerView: View {
    let start: CGPoint
    let end: CGPoint
    let label: String

    @State private var arrived = false
    @State private var pulse = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear

            Circle()
                .stroke(Color.blue.opacity(0.8), lineWidth: 3)
                .frame(width: pulse ? 64 : 28, height: pulse ? 64 : 28)
                .opacity(arrived ? (pulse ? 0 : 1) : 0)
                .position(end)

            ZStack(alignment: .topLeading) {
                Image(systemName: "cursorarrow")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Color.blue)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                if !label.isEmpty {
                    Text(label)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.blue))
                        .fixedSize()
                        .offset(x: 26, y: 26)
                }
            }
            .position(x: (arrived ? end.x : start.x) + 10, y: (arrived ? end.y : start.y) + 14)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(Motion.spring(response: 0.7, dampingFraction: 0.8)) {
                arrived = true
            }
            withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false).delay(0.6)) {
                pulse = true
            }
        }
    }
}
