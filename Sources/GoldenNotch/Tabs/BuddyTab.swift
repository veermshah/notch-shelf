import AppKit
import Combine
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
    @State private var talkHeight: CGFloat = 0
    @State private var panelHeight: CGFloat = 0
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
            HStack(spacing: 8) {
                BuddyLight(size: 18)
                Text("Buddy").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white)
            }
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
        VStack(alignment: .leading, spacing: 10) {
            if buddy.turns.isEmpty, buddy.notice == nil, buddy.phase == .idle || showsWords {
                welcome
            } else {
                conversation
            }
            if let question = buddy.review {
                ReviewBar(question: question, answer: buddy.finishReview)
            } else if let walk = buddy.walkthrough {
                WalkthroughBar(walk: walk, next: buddy.nextStep, stop: buddy.endWalkthrough)
            } else if showsWords {
                ListeningBar(transcript: buddy.transcript, isHeld: buddy.isHearing && !buddy.handsFree, done: buddy.toggleListening)
            } else {
                inputRow
            }
        }
        .onChange(of: fieldFocused) { focused in
            model.isTyping = focused
        }
        .onPreferenceChange(TalkHeightKey.self) { height in
            talkHeight = height
            fit()
        }
        .onChange(of: buddy.review) { _ in fit() }
    }

    /// Your words take the place of the text field, unless you're typing, or need its Stop button.
    private var showsWords: Bool { buddy.phase == .listening && !fieldFocused && draft.isEmpty && !buddy.controlling }

    /// A few sizes, so the panel grows a couple of times in a conversation and not with every line. It never
    /// shrinks before the next one.
    private func fit() {
        guard !buddy.turns.isEmpty else { return panelHeight = 0 }
        let needed = talkHeight + 10 + (buddy.review == nil ? 38 : 58) + NotchViewModel.contentMargins
        let steps: [CGFloat] = [NotchViewModel.contentHeight, 232, 280, 320]
        panelHeight = max(panelHeight, steps.first { $0 >= needed } ?? 320)
        model.fit?(.buddy, panelHeight)
    }

    /// Before the first question.
    private var welcome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            BuddyLight(size: 34, voice: buddy.voiceLevel.eraseToAnyPublisher())
            Text("What can I do for you?")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.top, 5)
            Text(buddy.isOnCall ? "Say “Buddy…”, or type. Claude sees the screen under your pointer." : "Hold ⌃⌥ and talk, or type. Claude sees the screen under your pointer.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.tertiary)
                .padding(.top, 2)
            HStack(spacing: 7) {
                ForEach(["What's on my screen?", "Label the buttons here", "What can you do?"], id: \.self) { idea in
                    Button(idea) { buddy.ask(idea) }.buttonStyle(IdeaButtonStyle())
                }
            }
            .padding(.top, 10)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            FadingScroll(top: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    // The question Buddy is waiting on is in the bar below, with its buttons.
                    let turns = buddy.turns.suffix(8).filter { (buddy.review == nil || $0.text != buddy.review) && !($0.text.isEmpty && !$0.isUser) }
                    ForEach(turns) { turn in
                        TurnBubble(turn: turn, voice: turn.id == turns.last?.id ? buddy.voiceLevel.eraseToAnyPublisher() : nil,
                                   onWorked: buddy.canSaveRecipe(turn) ? { buddy.markWorked(turn.id) } : nil)
                    }
                    StatusLine(buddy: buddy, showsWords: !showsWords)
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.top, 8)
                .background(GeometryReader { Color.clear.preference(key: TalkHeightKey.self, value: $0.size.height) })
            }
            .pinnedToBottom()
            .mask(
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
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
    }

    private var inputRow: some View {
        HStack(spacing: 4) {
            BarButton(symbol: "mic.fill", help: "Talk (or hold Control and Option)", action: buddy.toggleListening)
            BarButton(symbol: "waveform", isOn: buddy.handsFree,
                      help: buddy.handsFree ? "Stop listening (Control-Option-B)" : "Hands-free: keep listening and answer when you stop talking (Control-Option-B)",
                      action: buddy.toggleHandsFree)

            TextField(buddy.controlling ? "Tell Buddy something while it works" : "Ask about your screen, or for something to be done", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($fieldFocused)
                .onSubmit(send)
                .onReceive(NotificationCenter.default.publisher(for: .notchFieldEscape)) { _ in
                    if fieldFocused { draft = "" }
                }
                .padding(.leading, 4)

            BarButton(symbol: includeScreen ? "eye.fill" : "eye.slash", isDim: !includeScreen,
                      help: includeScreen ? "Claude will see your screen" : "Screen is not shared") { includeScreen.toggle() }
            BarButton(symbol: "square.and.pencil", help: "New chat", action: buddy.newChat)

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
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(hasText ? Color.black.opacity(0.85) : Color(white: 0.45))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(hasText ? Theme.gold : Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .help("Send")
        }
        .padding(.leading, 7)
        .padding(.trailing, 6)
        .frame(height: 38)
        .background(Capsule(style: .circular).fill(Color.white.opacity(0.085)))
        .overlay(Capsule(style: .circular).strokeBorder(Theme.gold.opacity(fieldFocused ? 0.45 : 0), lineWidth: 1))
        .animation(.easeOut(duration: 0.15), value: fieldFocused)
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        buddy.ask(text)
    }
}

/// How tall the conversation is.
private struct TalkHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// One of the small buttons in the bar.
private struct BarButton: View {
    let symbol: String
    var isOn = false
    var isDim = false
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isOn ? Theme.gold : Color.white.opacity(hover ? 0.95 : isDim ? 0.35 : 0.62))
                .frame(width: 26, height: 26)
                .background(Circle().fill(isOn ? Theme.gold.opacity(0.16) : Color.white.opacity(hover ? 0.09 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

/// Something to ask, one click away.
private struct IdeaButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(hover ? 1 : 0.82))
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.18 : hover ? 0.13 : 0.08)))
                .contentShape(Capsule())
                .onHover { hover = $0 }
        }
    }
}

/// Shown in place of the text field while Buddy hears you: your words as they come.
struct ListeningBar: View {
    let transcript: String
    /// With the talk keys or the microphone button; otherwise it notices by itself when you're done.
    let isHeld: Bool
    let done: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            EqualizerBars(color: Theme.gold, barCount: 5, maxHeight: 16)
            Text(transcript.isEmpty ? "Listening" : transcript)
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(transcript.isEmpty ? 0.55 : 0.96))
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 6)
            if isHeld {
                Button("Done", action: done).buttonStyle(AnswerButtonStyle())
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 5)
        .frame(height: 38)
        .background(Capsule(style: .circular).fill(Color.white.opacity(0.085)))
        .overlay(Capsule(style: .circular).strokeBorder(Theme.gold.opacity(0.45), lineWidth: 1))
    }
}

/// Shown in place of the text field while Buddy waits for your yes.
struct ReviewBar: View {
    let question: String
    let answer: (Bool) -> Void

    var body: some View {
        HStack(spacing: 11) {
            BuddyLight(size: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text("Buddy asks first")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                Text(question)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(question)
            }
            Spacer(minLength: 8)
            Button("Don't") { answer(false) }
                .buttonStyle(AnswerButtonStyle())
            Button("Allow") { answer(true) }
                .buttonStyle(AnswerButtonStyle(isYes: true))
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 54)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Theme.gold.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Theme.gold.opacity(0.28), lineWidth: 1))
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
        HStack(spacing: 11) {
            HStack(spacing: 4) {
                ForEach(0..<min(walk.steps.count, 9), id: \.self) { step in
                    Capsule()
                        .fill(step <= walk.index ? Theme.gold : Color.white.opacity(0.22))
                        .frame(width: step == walk.index ? 15 : 6, height: 6)
                }
            }
            .accessibilityLabel("Step \(walk.index + 1) of \(walk.steps.count)")
            .help("Step \(walk.index + 1) of \(walk.steps.count)")
            Text(walk.current.text.isEmpty ? "Click where the arrow points." : walk.current.text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.96))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 6)
            Button("Stop", action: stop)
                .buttonStyle(QuietTextButtonStyle())
                .help("Ends the walkthrough (Escape)")
                .padding(.trailing, 4)
            Button(walk.index + 1 < walk.steps.count ? "Next" : "Done", action: next)
                .buttonStyle(AnswerButtonStyle(isYes: true))
                .help("Clicking the spot the arrow points at moves on too")
        }
        .padding(.leading, 15)
        .padding(.trailing, 5)
        .frame(height: 38)
        .background(Capsule(style: .circular).fill(Color.white.opacity(0.085)))
        .animation(Motion.spring(response: 0.3, dampingFraction: 0.8), value: walk.index)
    }
}

private struct TurnBubble: View {
    static func caption(for turn: BuddyController.Turn) -> String {
        switch (turn.usedScreen, turn.appName) {
        case (true, let app?): return "Saw your screen  ·  \(app)"
        case (true, nil): return "Saw your screen"
        case (false, let app?): return "Asked in \(app)"
        default: return ""
        }
    }

    let turn: BuddyController.Turn
    /// The answer being read aloud: its light moves with the voice.
    var voice: AnyPublisher<Float?, Never>?
    /// Shown under an answer about an app: saves its steps to that app's guide.
    var onWorked: (() -> Void)?

    var body: some View {
        if turn.isUser {
            // Your questions: right-aligned in a soft bubble.
            HStack {
                Spacer(minLength: 160)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(turn.text)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.11)))
                    if turn.usedScreen || turn.appName != nil {
                        Text(Self.caption(for: turn))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.trailing, 3)
                    }
                }
            }
        } else {
            // Claude's answers: plain text with a small mark, kept to a readable line length.
            HStack(alignment: .top, spacing: 9) {
                BuddyLight(size: 16, voice: voice)
                    .padding(.top, 0.5)
                VStack(alignment: .leading, spacing: 5) {
                    Text(turn.text)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .lineSpacing(3)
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

/// What Buddy is doing right now, where its answer will be.
private struct StatusLine: View {
    @ObservedObject var buddy: BuddyController
    /// What Buddy hears, when the bar below doesn't show it.
    let showsWords: Bool

    var body: some View {
        if let doing {
            HStack(spacing: 9) {
                BuddyLight(size: 16, mood: .thinking)
                Text(doing)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
            }
        } else if buddy.phase == .idle || buddy.phase == .answering, let notice = buddy.notice {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.gold)
                    .frame(width: 16)
                    .padding(.top, 1)
                Text(notice)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 600, alignment: .leading)
        }
    }

    private var doing: String? {
        if buddy.phase == .listening { return !showsWords ? nil : buddy.transcript.isEmpty ? "Listening…" : buddy.transcript }
        if buddy.isReadingWindow, buddy.isCapturingScreen { return "Looking at your screen and this window…" }
        if buddy.isReadingWindow { return "Reading this window…" }
        if buddy.isCapturingScreen { return "Looking at your screen…" }
        if buddy.phase == .thinking { return "Thinking…" }
        // The answer has begun, but there are no words yet.
        if buddy.phase == .answering, let last = buddy.turns.last, !last.isUser, last.text.isEmpty { return "Thinking…" }
        return nil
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
