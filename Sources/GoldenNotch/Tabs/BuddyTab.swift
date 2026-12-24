import AppKit
import SwiftUI

struct BuddyTab: View {
    @ObservedObject var buddy: BuddyController
    @ObservedObject var model: NotchViewModel
    @ObservedObject private var board = DrawingBoard.shared
    var openSettings: () -> Void

    init(buddy: BuddyController, model: NotchViewModel, openSettings: @escaping () -> Void) {
        self.buddy = buddy
        self.model = model
        self.openSettings = openSettings
    }

    @AppStorage(Prefs.Key.buddyEnabled) private var enabled = false
    @AppStorage(Prefs.Key.buddyIncludeScreen) private var includeScreen = true
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        if !enabled || !buddy.hasAPIKey {
            setup
        } else {
            chat
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "Buddy", symbol: "sparkles")
            HintText(text: "Ask Claude about what's on your screen, by voice or by typing. When you ask, your question and a screenshot of the screen under your pointer go to Anthropic. Your voice is turned into text on this Mac. " + BuddyCopy.keyExplainer)
            HStack(spacing: 8) {
                Button("Set Up in Settings", action: openSettings)
                    .buttonStyle(PillButtonStyle(prominent: true))
                Button("Get a Key") { NSWorkspace.shared.open(BuddyCopy.keysURL) }
                    .buttonStyle(PillButtonStyle())
                    .help("Opens Anthropic's API keys page in your browser")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chat: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                FadingScroll(top: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        if buddy.turns.isEmpty {
                            HintText(text: buddy.isOnCall ? "Say “Buddy” and what you want, or type below. Buddy can answer questions about your screen, point and draw on it, or do things for you." : "Hold Control and Option (or Command and Option) and ask out loud, or type below. Claude sees the screen under your pointer, and can point at things, draw on it, or do things for you.")
                        }
                        // The question Buddy is waiting on is in the bar below, with its buttons.
                        ForEach(buddy.turns.suffix(8).filter { buddy.review == nil || $0.text != buddy.review }) { turn in
                            TurnBubble(turn: turn, onWorked: buddy.canSaveRecipe(turn) ? { buddy.markWorked(turn.id) } : nil)
                        }
                        StatusLine(buddy: buddy)
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.top, 14)
                }
                .pinnedToBottom()
                .mask(
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                        Color.black
                    }
                )
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: buddy.turns) { _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .onChange(of: buddy.phase) { _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }

            if let question = buddy.review {
                ReviewBar(question: question, answer: buddy.finishReview)
            } else if let walk = buddy.walkthrough {
                WalkthroughBar(walk: walk, next: buddy.nextStep, stop: buddy.endWalkthrough)
            } else {
                inputRow
            }
        }
        .onChange(of: fieldFocused) { focused in
            model.isTyping = focused
        }
    }

    private var inputRow: some View {
            HStack(spacing: 6) {
                Button {
                    buddy.toggleListening()
                } label: {
                    Image(systemName: buddy.phase == .listening ? "stop.circle.fill" : "mic.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(buddy.phase == .listening ? Color.red : Color.white.opacity(0.7))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Talk (or hold Control and Option)")

                Button(action: buddy.toggleHandsFree) {
                    Image(systemName: buddy.handsFree ? "waveform.circle.fill" : "waveform")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(buddy.handsFree ? ActivityTint.privacy.color() : Color(white: 0.6))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(buddy.handsFree ? "Stop listening (Control-Option-B)" : "Hands-free: keep listening and answer when you stop talking (Control-Option-B)")

                TextField(buddy.controlling ? "Tell Buddy something while it works" : "Ask Claude about your screen", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($fieldFocused)
                    .onSubmit(send)
                    .onReceive(NotificationCenter.default.publisher(for: .notchFieldEscape)) { _ in
                        if fieldFocused { draft = "" }
                    }

                Button {
                    includeScreen.toggle()
                } label: {
                    Image(systemName: includeScreen ? "eye.fill" : "eye.slash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(white: includeScreen ? 0.75 : 0.45))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(includeScreen ? "Claude will see your screen" : "Screen is not shared")

                Button {
                    buddy.newChat()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(white: 0.6))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("New chat")

                if board.isShowing {
                    Button("Clear Drawings") { board.clear() }
                        .buttonStyle(PillButtonStyle())
                        .help("Takes Buddy's drawings off the screen (Escape)")
                }
                if buddy.controlling {
                    Button("Stop", action: buddy.stopForEscape)
                        .buttonStyle(PillButtonStyle(tint: ActivityTint.needsYou.color()))
                        .help("Stops Buddy at once (Escape)")
                }

                let hasText = !draft.trimmingCharacters(in: .whitespaces).isEmpty
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(hasText ? Color.black : Color(white: 0.4))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(hasText ? Color.white : Color(white: 0.16)))
                }
                .buttonStyle(.plain)
                .help("Send")
            }
            .padding(.leading, 6)
            .padding(.trailing, 4)
            .frame(height: 32)
            .background(Capsule().fill(Color.white.opacity(0.09)))
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        buddy.ask(text)
    }
}

/// Shown in place of the text field while Buddy waits for your yes.
struct ReviewBar: View {
    let question: String
    let answer: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ActivityTint.needsYou.color())
            Text(question)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.95))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .help(question)
            Spacer(minLength: 6)
            Button("Don't") { answer(false) }
                .buttonStyle(PillButtonStyle())
            Button("Allow") { answer(true) }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .frame(minHeight: 32)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.09)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Buddy asks: \(question)")
    }
}

/// Shown in place of the text field while Buddy walks you through steps.
private struct WalkthroughBar: View {
    let walk: BuddyController.Walkthrough
    let next: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(walk.index + 1) of \(walk.steps.count)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.black)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Capsule().fill(Color.white.opacity(0.9)))
            Text(walk.current.text.isEmpty ? "Click where the arrow points." : walk.current.text)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 6)
            Button(walk.index + 1 < walk.steps.count ? "Next" : "Done", action: next)
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("Clicking the spot the arrow points at moves on too")
            Button("Stop", action: stop)
                .buttonStyle(QuietTextButtonStyle())
                .help("Ends the walkthrough (Escape)")
        }
        .padding(.leading, 6)
        .padding(.trailing, 6)
        .frame(height: 32)
        .background(Capsule().fill(Color.white.opacity(0.09)))
    }
}

private struct TurnBubble: View {
    static func caption(for turn: BuddyController.Turn) -> String {
        switch (turn.usedScreen, turn.appName) {
        case (true, let app?): return "Shared screen · \(app)"
        case (true, nil): return "Shared screen"
        case (false, let app?): return "Asked in \(app)"
        default: return ""
        }
    }

    let turn: BuddyController.Turn
    /// Shown under an answer about an app: saves its steps to that app's guide.
    var onWorked: (() -> Void)?

    var body: some View {
        if turn.isUser {
            // Your questions: right-aligned in a soft bubble.
            HStack {
                Spacer(minLength: 160)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(turn.text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.1)))
                    if turn.usedScreen || turn.appName != nil {
                        Label(Self.caption(for: turn), systemImage: turn.usedScreen ? "camera.viewfinder" : "macwindow")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
            }
        } else {
            // Claude's answers: plain text with a small mark, kept to a readable line length.
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ActivityTint.purple.color())
                    .frame(width: 14)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(turn.text.isEmpty ? "..." : turn.text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if turn.savedAsRecipe {
                        Label("Saved to this app's guide", systemImage: "checkmark")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                    } else if let onWorked {
                        Button(action: onWorked) {
                            Label("This worked", systemImage: "hand.thumbsup")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(QuietTextButtonStyle())
                        .help("Saves these steps to this app's guide on your Mac, so Buddy answers the same way next time")
                    }
                }
                .frame(maxWidth: 540, alignment: .leading)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct StatusLine: View {
    @ObservedObject var buddy: BuddyController

    var body: some View {
        Group {
            switch buddy.phase {
            case .listening:
                Label(buddy.transcript.isEmpty ? "Listening..." : buddy.transcript, systemImage: "mic.fill")
                    .foregroundStyle(Color.red)
            case .thinking:
                Label(buddy.isReadingWindow ? "Reading this window..." : buddy.isCapturingScreen ? "Looking at your screen..." : "Thinking...", systemImage: "sparkles")
                    .foregroundStyle(Color.purple)
            case .answering, .idle:
                if let notice = buddy.notice {
                    Label(notice, systemImage: "info.circle")
                        .foregroundStyle(Color.orange)
                }
            }
        }
        .font(.system(size: 11, weight: .medium))
        .fixedSize(horizontal: false, vertical: true)
    }
}

private extension View {
    /// Starts the transcript at its newest message (macOS 14 and later; older versions scroll there on change).
    @ViewBuilder
    func pinnedToBottom() -> some View {
        if #available(macOS 14.0, *) {
            self.defaultScrollAnchor(.bottom)
        } else {
            self
        }
    }
}
