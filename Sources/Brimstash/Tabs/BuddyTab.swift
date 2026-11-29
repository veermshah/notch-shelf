import AppKit
import SwiftUI

struct BuddyTab: View {
    @ObservedObject var buddy: BuddyController
    @ObservedObject var model: NotchViewModel
    var openSettings: () -> Void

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
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        if buddy.turns.isEmpty {
                            HintText(text: "Hold Control and Option and ask out loud, or type below. Claude sees the screen under your pointer and can point at things for you.")
                        }
                        ForEach(buddy.turns.suffix(8)) { turn in
                            TurnBubble(turn: turn)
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

                TextField("Ask Claude about your screen", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($fieldFocused)
                    .onSubmit(send)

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
        .onChange(of: fieldFocused) { focused in
            model.isTyping = focused
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        buddy.ask(text)
    }
}

private struct TurnBubble: View {
    let turn: BuddyController.Turn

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
                    if turn.usedScreen {
                        Label("Shared screen", systemImage: "camera.viewfinder")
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
                Text(turn.text.isEmpty ? "..." : turn.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.95))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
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
                Label(buddy.isCapturingScreen ? "Looking at your screen..." : "Thinking...", systemImage: "sparkles")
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
