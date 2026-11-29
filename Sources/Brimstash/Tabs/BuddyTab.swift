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
            HintText(text: "Ask Claude about what's on your screen, by voice or by typing. It's off until you turn it on and add your Claude API key. When you ask something, your question and a screenshot of the screen under your pointer go to Anthropic. Your voice is turned into text on this Mac.")
            Button("Set Up in Settings", action: openSettings)
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chat: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        if buddy.turns.isEmpty {
                            HintText(text: "Hold Control, Option and Space and ask out loud, or type below. Claude sees the screen under your pointer and can point at things for you.")
                        }
                        ForEach(buddy.turns.suffix(8)) { turn in
                            TurnBubble(turn: turn)
                        }
                        StatusLine(buddy: buddy)
                        Color.clear.frame(height: 1).id("bottom")
                    }
                }
                .onChange(of: buddy.turns) { _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .onChange(of: buddy.phase) { _ in
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }

            HStack(spacing: 8) {
                Button {
                    buddy.toggleListening()
                } label: {
                    Image(systemName: buddy.phase == .listening ? "stop.circle.fill" : "mic.fill")
                        .foregroundStyle(buddy.phase == .listening ? Color.red : Color.white)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Talk (or hold Control, Option and Space)")

                TextField("Ask Claude about your screen", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($fieldFocused)
                    .onSubmit(send)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.1)))

                Button {
                    includeScreen.toggle()
                } label: {
                    Image(systemName: includeScreen ? "eye.fill" : "eye.slash")
                        .foregroundStyle(includeScreen ? Color.white : Color.white.opacity(0.5))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(includeScreen ? "Claude will see your screen" : "Screen is not shared")

                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 18))
                }
                .buttonStyle(.plain)
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)

                Button {
                    buddy.newChat()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("New chat")
            }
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
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: turn.isUser ? "person.fill" : "sparkles")
                .font(.system(size: 10))
                .foregroundStyle(turn.isUser ? Color.white.opacity(0.5) : Color.purple)
                .frame(width: 14)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(turn.text.isEmpty ? "..." : turn.text)
                    .font(.system(size: 12, weight: turn.isUser ? .medium : .regular))
                    .foregroundStyle(Color.white.opacity(turn.isUser ? 0.75 : 0.95))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if turn.usedScreen {
                    Label("Shared screen", systemImage: "camera.viewfinder")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.white.opacity(0.4))
                }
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
