import AppKit
import SwiftUI

/// A small picker for how a second display is used, like Windows + P: Extend or Mirror.
/// The shortcut only exists while a second display is connected, so it never takes
/// Command-Shift-P away from other apps on the laptop screen alone.
@MainActor
final class ProjectionPicker: NSObject, NSWindowDelegate {
    enum Mode: String, CaseIterable, Identifiable {
        case extend, mirror
        var id: String { rawValue }
        var title: String { self == .extend ? "Extend" : "Mirror" }
        var detail: String { self == .extend ? "Separate desktops" : "Same picture on both" }
        var symbol: String { self == .extend ? "rectangle.split.2x1" : "rectangle.on.rectangle" }
    }

    final class State: ObservableObject {
        @Published var selection: Mode = .extend
        @Published var current: Mode = .extend
    }

    static let shared = ProjectionPicker()

    private let state = State()
    private var panel: NSPanel?
    private var monitor: Any?

    var isShown: Bool { panel?.isVisible == true }

    /// The shortcut: opens the picker, or moves to the next choice while it is open.
    func toggle() {
        guard QuickTools.hasSecondDisplay else {
            QuickTools.note("No second display", symbol: "display")
            return
        }
        if isShown {
            state.selection = Self.next(after: state.selection)
        } else {
            show()
        }
    }

    static func next(after mode: Mode) -> Mode {
        let all = Mode.allCases
        return all[((all.firstIndex(of: mode) ?? 0) + 1) % all.count]
    }

    private func show() {
        state.current = QuickTools.isMirroring ? .mirror : .extend
        state.selection = state.current
        let size = CGSize(width: 316, height: 148)
        let panel = self.panel ?? ClipboardFloatingPanel(contentRect: CGRect(origin: .zero, size: size))
        panel.delegate = self
        panel.isMovableByWindowBackground = false
        panel.contentView = NSHostingView(rootView: ProjectionPickerView(state: state) { [weak self] mode in
            self?.apply(mode)
        })
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2 + frame.height * 0.12, width: size.width, height: size.height), display: true)
        }
        self.panel = panel
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            panel.animator().alphaValue = 1
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isShown else { return event }
            switch event.keyCode {
            case 53: self.close()                                   // Esc
            case 36, 76, 49: self.apply(self.state.selection)       // Return, Enter, Space
            case 123, 124, 48, 35:                                  // arrows, Tab, P
                self.state.selection = Self.next(after: self.state.selection)
            default: return event
            }
            return nil
        }
    }

    private func apply(_ mode: Mode) {
        close()
        guard mode != state.current else { return }
        QuickTools.setMirroring(mode == .mirror)
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

private struct ProjectionPickerView: View {
    @ObservedObject var state: ProjectionPicker.State
    var onPick: (ProjectionPicker.Mode) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ProjectionPicker.Mode.allCases) { mode in
                let selected = state.selection == mode
                Button {
                    onPick(mode)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 26, weight: .medium))
                            .frame(height: 34)
                        Text(mode.title).font(.system(size: 13, weight: .semibold))
                        Text(state.current == mode ? "In use now" : mode.detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(selected ? 0.16 : 0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Color(red: 1.0, green: 0.84, blue: 0.30) : Color.white.opacity(0.08), lineWidth: selected ? 1.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { state.selection = mode } }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .animation(.easeOut(duration: 0.12), value: state.selection)
    }
}
