import AppKit
import Combine
import SwiftUI

/// Buddy beside your pointer: a small marker that appears while you talk to Buddy and follows the
/// pointer, showing what it hears, that it is thinking, and the answer as it arrives. It never takes
/// clicks, and it leaves a moment after Buddy is done.
@MainActor
final class BuddyCompanion {
    final class State: ObservableObject {
        enum Mode: Equatable { case listening, thinking, answering, notice }
        @Published var mode = Mode.listening
        @Published var text = ""
        @Published var shown = false
    }

    private let buddy: BuddyController
    private let state = State()
    private var panel: NSPanel?
    private var follow: Timer?
    private var watchers: Set<AnyCancellable> = []
    private var hideWork: DispatchWorkItem?
    static let size = CGSize(width: 300, height: 120)

    init(buddy: BuddyController) {
        self.buddy = buddy
        buddy.$phase.combineLatest(buddy.$transcript, buddy.$turns, buddy.$notice)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] phase, transcript, turns, notice in
                self?.update(phase: phase, transcript: transcript, turns: turns, notice: notice)
            }
            .store(in: &watchers)
    }

    /// What to show for Buddy's current state; nil when there is nothing to say.
    /// The answer itself is never shown here: it is in the notch and read aloud, and a growing block of
    /// text beside the pointer gets in the way. While Buddy controls the Mac, a few words say what it is doing.
    static func content(phase: BuddyController.Phase, transcript: String, lastAnswer: String?, notice: String?, controlling: Bool = false) -> (State.Mode, String)? {
        switch phase {
        case .listening: return (.listening, tail(transcript, limit: 70))
        case .thinking: return (.thinking, "")
        case .answering:
            guard controlling else { return nil }
            let status = lastAnswer ?? ""
            return (.answering, status.count > 70 ? String(status.prefix(69)) + "…" : (status.isEmpty ? "Working" : status))
        case .idle:
            if let notice, !notice.isEmpty { return (.notice, String(notice.prefix(160))) }
            return nil
        }
    }

    /// The end of a long answer, cut at a word, so the newest words are always the ones on screen.
    static func tail(_ text: String, limit: Int = 220) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let end = String(trimmed.suffix(limit))
        guard let space = end.firstIndex(of: " ") else { return "…" + end }
        return "…" + end[end.index(after: space)...]
    }

    private var wasBusy = false

    private func update(phase: BuddyController.Phase, transcript: String, turns: [BuddyController.Turn], notice: String?) {
        guard Prefs.buddyCompanion, !SnapshotMode.isActive else { hide(); return }
        let answer = turns.last.flatMap { $0.isUser ? nil : $0.text }
        if phase != .idle { wasBusy = true }
        // A notice only belongs beside the pointer right after something you just did.
        guard let (mode, text) = Self.content(phase: phase, transcript: transcript, lastAnswer: answer, notice: wasBusy ? notice : nil, controlling: buddy.controlling) else {
            if wasBusy {
                if phase == .idle { wasBusy = false }
                scheduleHide(after: 0.3)
            }
            return
        }
        hideWork?.cancel()
        state.mode = mode
        state.text = text
        show()
        if phase == .idle {
            wasBusy = false
            scheduleHide(after: 6)
        }
    }

    private func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        place()
        if !panel.isVisible { panel.orderFrontRegardless() }
        if !state.shown { withAnimation(Motion.spring(response: 0.3, dampingFraction: 0.78)) { state.shown = true } }
        if follow == nil {
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.place() }
            }
            RunLoop.main.add(timer, forMode: .common)
            follow = timer
        }
    }

    /// Below and to the right of the pointer, flipping to the other side near a screen edge.
    private func place() {
        guard let panel else { return }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        let frame = screen?.frame ?? .zero
        var origin = CGPoint(x: pointer.x + 14, y: pointer.y - Self.size.height - 10)
        if origin.x + Self.size.width > frame.maxX { origin.x = pointer.x - 14 - Self.size.width }
        if origin.y < frame.minY { origin.y = pointer.y + 14 }
        panel.setFrameOrigin(origin)
    }

    private func scheduleHide(after seconds: TimeInterval) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func hide() {
        hideWork?.cancel()
        guard state.shown || panel?.isVisible == true else { return }
        withAnimation(.easeIn(duration: 0.18)) { state.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self, !self.state.shown else { return }
            self.follow?.invalidate()
            self.follow = nil
            self.panel?.orderOut(nil)
        }
    }

    /// For rendered screenshots: the bubble with a long answer in it.
    static func preview(_ text: String) -> some View {
        let state = State()
        state.mode = .answering
        state.text = tail(text)
        state.shown = true
        return BuddyCompanionView(state: state).frame(width: size.width, height: size.height)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.sharingType = Prefs.hideFromCapture ? .none : .readOnly
        panel.contentView = NSHostingView(rootView: BuddyCompanionView(state: state))
        return panel
    }
}

struct BuddyCompanionView: View {
    @ObservedObject var state: BuddyCompanion.State

    private var tint: Color { Color(red: 1.0, green: 0.78, blue: 0.22) }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            // The marker itself: a small golden pointer, like a second cursor that belongs to Buddy.
            Image(systemName: "location.north.fill")
                .font(.system(size: 15, weight: .bold))
                .rotationEffect(.degrees(-45))
                .foregroundStyle(tint)
                .shadow(color: tint.opacity(0.7), radius: state.mode == .thinking ? 7 : 3)
                .frame(width: 18, height: 18)
            bubble
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .scaleEffect(state.shown ? 1 : 0.6, anchor: .topLeading)
        .opacity(state.shown ? 1 : 0)
        .animation(Motion.spring(response: 0.3, dampingFraction: 0.8), value: state.mode)
    }

    @ViewBuilder
    private var bubble: some View {
        HStack(alignment: .top, spacing: 7) {
            switch state.mode {
            case .listening: ListeningBars(tint: tint)
            case .thinking: ThinkingDots(tint: tint)
            case .answering, .notice: EmptyView()
            }
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(state.mode == .listening ? 0.8 : 0.96))
                    .lineSpacing(1.5)
                    .lineLimit(4)
                    .truncationMode(.head)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.black.opacity(0.9)))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .padding(.top, 10)
    }

    private var label: String {
        switch state.mode {
        case .listening: return state.text.isEmpty ? "Listening" : state.text
        case .thinking: return "Thinking"
        case .answering, .notice: return state.text
        }
    }
}

private struct ListeningBars: View {
    let tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(tint)
                        .frame(width: 2.5, height: Motion.reduced ? 9 : 5 + 9 * abs(sin(time * 5 + Double(index) * 0.9)))
                }
            }
            .frame(height: 16)
        }
    }
}

private struct ThinkingDots: View {
    let tint: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(tint)
                        .frame(width: 4.5, height: 4.5)
                        .opacity(Motion.reduced ? 0.8 : 0.35 + 0.65 * abs(sin(time * 3 + Double(index) * 0.7)))
                }
            }
            .frame(height: 16)
        }
    }
}
