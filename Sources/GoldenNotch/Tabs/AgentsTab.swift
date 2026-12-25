import AppKit
import SwiftUI

/// Claude Code sessions and permission requests. Allow once or Deny; nothing is ever allowed automatically.
struct AgentsTab: View {
    @ObservedObject var agents: AgentCenter
    var openSettings: () -> Void
    /// Told how tall the panel has to be for a request.
    var fit: (CGFloat) -> Void = { _ in }
    @AppStorage(Prefs.Extra.agentsEnabled) private var enabled = false

    var body: some View {
        if !enabled {
            NotchCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "Claude Code", symbol: "chevron.left.forwardslash.chevron.right")
                    HintText(text: "See what Claude Code is doing, and approve or deny its requests from the notch. It works through a few hooks in Claude Code's settings, which you can review before they're added.")
                    Button("Set Up in Settings", action: openSettings)
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        } else if let request = agents.requests.first {
            // A waiting request takes the space; the other sessions shrink to one row of chips under it.
            VStack(alignment: .leading, spacing: RequestCard.gap) {
                RequestCard(request: request, more: agents.requests.count - 1, agents: agents)
                    // Another request is another card: its own countdown, its own reading.
                    .id(request.id)
                if !agents.sessions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(agents.sessions.sorted { $0.updatedAt > $1.updatedAt }) { session in
                                SessionChip(session: session, label: agents.label(forSession: session.id)) { agents.focus(session) }
                            }
                        }
                    }
                }
            }
            // As tall as it is, whatever the panel's height, so the buttons are never cut off.
            .fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { Color.clear.preference(key: CardHeightKey.self, value: $0.size.height) })
            .onPreferenceChange(CardHeightKey.self) { if $0 > 0 { fit(($0 + NotchViewModel.contentMargins).rounded(.up)) } }
        } else {
            NotchCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "Sessions", symbol: "chevron.left.forwardslash.chevron.right")
                        .frame(height: 16)
                    if agents.sessions.isEmpty {
                        HintText(text: "No Claude Code sessions yet. Start one in your terminal and it shows up here.")
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 4) {
                                ForEach(agents.sessions.sorted { $0.updatedAt > $1.updatedAt }) { session in
                                    SessionRow(session: session, label: agents.label(forSession: session.id)) { agents.focus(session) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// A session as a small chip: its state dot and project; click to bring its terminal forward.
private struct SessionChip: View {
    let session: AgentCenter.Session
    var label: String
    var focus: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: focus) {
            HStack(spacing: 6) {
                Circle().fill(SessionRow.color(for: session.state)).frame(width: 6, height: 6)
                Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Color.white.opacity(0.92)).lineLimit(1)
                Text(session.state.title).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
            }
            .padding(.horizontal, 11)
            .frame(height: RequestCard.chips)
            .background(Capsule().fill(Color.white.opacity(hover ? 0.13 : 0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Bring its terminal to the front")
    }
}

private struct SessionRow: View {
    let session: AgentCenter.Session
    var label: String
    var focus: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: focus) {
            HStack(spacing: 10) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Text(session.folder)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.tertiary)
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer(minLength: 8)
                Text(session.state.title)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(isHovering ? 0.8 : 0.3))
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(isHovering ? 0.1 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(session.terminal == nil ? session.folder : "Bring its terminal to the front")
    }

    private var color: Color { Self.color(for: session.state) }

    static func color(for state: AgentCenter.State) -> Color {
        switch state {
        case .working: return Color.white.opacity(0.95)
        case .waiting: return Theme.gold
        case .idle: return Color.white.opacity(0.32)
        }
    }
}

/// The waiting permission request: what it wants in plain words, the exact command, and the answer buttons.
struct RequestCard: View {
    let request: AgentCenter.Request
    let more: Int
    @ObservedObject var agents: AgentCenter
    /// Requests whose whole text has been on screen (short ones at once, long ones after scrolling).
    @State private var readToEnd: Set<UUID> = []
    @State private var askHover = false

    private var deadline: Date { request.receivedAt.addingTimeInterval(Prefs.agentsTimeout) }

    static let boxSpace = "request-box"
    static let boxHeight: CGFloat = 160
    static let gap: CGFloat = 13
    static let chips: CGFloat = 26
    private static let header: CGFloat = 34
    private static let answers: CGFloat = 28
    private static let inset: CGFloat = 11
    private static let top: CGFloat = 4
    private static let lineSpacing: CGFloat = 2.5
    private static let fontSize: CGFloat = 12

    /// The end of the text counts as seen once it is inside the box (a few points of slack for rounding).
    static func endIsVisible(_ end: CGFloat, boxHeight: CGFloat = RequestCard.boxHeight) -> Bool {
        end > 0 && end <= boxHeight + 4
    }

    /// The text as it is shown: a shell command has each of its commands on a line of its own.
    static func shown(_ request: AgentCenter.Request) -> AttributedString {
        let detail = CommandLook.visible(request.detail.isEmpty ? request.tool : request.detail)
        if request.tool == "Bash" { return CommandLook.styled(detail, size: fontSize) }
        var plain = AttributedString(detail)
        plain.font = .system(size: fontSize, design: .monospaced)
        plain.foregroundColor = Color.white.opacity(0.9)
        return plain
    }

    /// How tall the open panel will have to be for it, so it opens at the right size.
    static func height(for request: AgentCenter.Request, width: CGFloat, hasSessions: Bool) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        // More than fits in the box doesn't make it taller.
        let text = String(String(shown(request).characters).prefix(4_000))
        let lines = (text as NSString).boundingRect(with: CGSize(width: width - 90, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                    attributes: [.font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular), .paragraphStyle: paragraph])
        let box = min(boxHeight, lines.height + inset * 2)
        return (top + header + gap + box + gap + answers + (hasSessions ? gap + chips : 0) + NotchViewModel.contentMargins).rounded(.up)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            HStack(spacing: 11) {
                ClaudeMark().fill(ClaudeMark.color)
                    .frame(width: 17, height: 17)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(ClaudeMark.color.opacity(0.14)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Claude \(AgentCenter.verb(for: request.tool))")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Text("\(agents.label(for: request))  ·  \(request.tool)" + (more > 0 ? "  ·  \(more) more waiting" : ""))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 12)
                // Time left to answer before Claude Code asks in its terminal instead.
                (Text(moveText) + Text(timerInterval: Date()...max(Date(), deadline), countsDown: true))
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                CountdownRing(deadline: deadline, total: Prefs.agentsTimeout)
            }
            .frame(height: Self.header)

            // The whole command or path, scrollable past 160 points, never cut short.
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Self.shown(request))
                        .lineSpacing(Self.lineSpacing)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 13)
                        .padding(.vertical, Self.inset)
                    // Where the end of the text sits inside the box: Allow Once waits until it has been
                    // on screen. Measured, because an "appeared" callback here didn't fire reliably.
                    GeometryReader { proxy in
                        Color.clear.preference(key: RequestEndKey.self, value: proxy.frame(in: .named(Self.boxSpace)).maxY)
                    }
                    .frame(height: 1)
                }
            }
            .coordinateSpace(name: Self.boxSpace)
            .onPreferenceChange(RequestEndKey.self) { end in
                if RequestCard.endIsVisible(end), !readToEnd.contains(request.id) { readToEnd.insert(request.id) }
            }
            .frame(maxHeight: Self.boxHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.07)))

            HStack(spacing: 8) {
                let read = readToEnd.contains(request.id)
                let byKey = agents.answerKeysWork && read && AgentCenter.review(request.detail.isEmpty ? request.tool : request.detail).shown
                Button { if agents.canBeAnswered { agents.decide(request, .allow) } } label: {
                    HStack(spacing: 8) {
                        Text(read ? "Allow Once" : "Scroll to Read It All")
                        if byKey { KeyCaps(keys: "⌃⌥⌘Y", onGold: true) }
                    }
                }
                .buttonStyle(AnswerButtonStyle(isYes: true))
                .disabled(!read)
                .help(read ? "Lets Claude Code do this once." : "Scroll to the end of the request first, so nothing is approved unseen.")
                Button { if agents.canBeAnswered { agents.decide(request, .deny) } } label: {
                    HStack(spacing: 8) {
                        Text("Deny")
                        if agents.answerKeysWork { KeyCaps(keys: "⌃⌥⌘N") }
                    }
                }
                .buttonStyle(AnswerButtonStyle())
                Spacer(minLength: 8)
                Button { agents.askInTerminal(request) } label: {
                    HStack(spacing: 5) {
                        Text("Answer there now")
                        Image(systemName: "arrow.up.forward").font(.system(size: 9.5, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(askHover ? Color.white : Theme.secondary)
                .onHover { askHover = $0 }
                .help("Claude Code asks in the \(agents.terminalName(for: request)) window running \(agents.folder(for: request)) instead.")
            }
            .frame(height: Self.answers)
        }
        .padding(.top, Self.top)
    }

    private var moveText: String {
        let name = agents.terminalName(for: request)
        return name == "Your terminal" ? "Moves to your terminal in " : "Moves to \(name) in "
    }
}

private struct CardHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Bottom edge of a request's text, in its scroll box.
private struct RequestEndKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
