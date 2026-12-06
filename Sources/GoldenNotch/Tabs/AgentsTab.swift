import AppKit
import SwiftUI

/// Claude Code sessions and permission requests. Allow once or Deny; nothing is ever allowed automatically.
struct AgentsTab: View {
    @ObservedObject var agents: AgentCenter
    var openSettings: () -> Void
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
            VStack(alignment: .leading, spacing: 8) {
                RequestCard(request: request, more: agents.requests.count - 1, agents: agents)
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
                Text(label).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                Text(session.state.title).font(.system(size: 10.5)).foregroundStyle(Theme.tertiary)
            }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Capsule().fill(Color.white.opacity(hover ? 0.12 : 0.06)))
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
        case .working: return ActivityTint.info.color().opacity(0.9)
        case .waiting: return ActivityTint.needsYou.color()
        case .idle: return ActivityTint.green.color()
        }
    }
}

/// The waiting permission request: what it wants in plain words, the exact command, and the answer buttons.
struct RequestCard: View {
    let request: AgentCenter.Request
    let more: Int
    @ObservedObject var agents: AgentCenter
    @State private var remaining: CGFloat = 1
    /// Requests whose whole text has been on screen (short ones at once, long ones after scrolling).
    @State private var readToEnd: Set<UUID> = []
    @State private var askHover = false

    private var deadline: Date { request.receivedAt.addingTimeInterval(Prefs.agentsTimeout) }

    static let boxSpace = "request-box"
    static let boxHeight: CGFloat = 160
    /// The end of the text counts as seen once it is inside the box (a few points of slack for rounding).
    static func endIsVisible(_ end: CGFloat, boxHeight: CGFloat = RequestCard.boxHeight) -> Bool {
        end > 0 && end <= boxHeight + 4
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(ActivityTint.needsYou.color())
                Text("\(agents.label(for: request)) \(AgentCenter.verb(for: request.tool))")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(request.tool)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                Spacer()
                if more > 0 {
                    Text("+\(more) more")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                }
            }
            // The whole command or path, scrollable past 160 points, never cut short.
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(request.detail.isEmpty ? request.tool : request.detail)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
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
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.35)))

            Spacer(minLength: 0)

            // Time left to answer before Claude Code asks in its terminal instead.
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(ActivityTint.needsYou.color().opacity(0.8))
                        .frame(width: proxy.size.width * remaining)
                }
            }
            .frame(height: 2)
            .onAppear {
                // Starts at the real time left, so reopening the panel doesn't refill it.
                let left = deadline.timeIntervalSinceNow
                remaining = left > 0 ? CGFloat(left / Prefs.agentsTimeout) : 0
                if left > 0 { withAnimation(.linear(duration: left)) { remaining = 0 } }
            }

            HStack(spacing: 6) {
                let read = readToEnd.contains(request.id)
                Button(read ? "Allow Once" : "Scroll to Read It All") { agents.decide(request, .allow) }
                    .buttonStyle(PillButtonStyle(prominent: read, tint: ActivityTint.good.color()))
                    .disabled(!read)
                    .help(read ? "Lets Claude Code do this once." : "Scroll to the end of the request first, so nothing is approved unseen.")
                if agents.answerKeysWork, read, AgentCenter.review(request.detail.isEmpty ? request.tool : request.detail).shown { keyHint("⌃⌥⌘Y") }
                Button("Deny") { agents.decide(request, .deny) }
                    .buttonStyle(PillButtonStyle())
                    .padding(.leading, 4)
                if agents.answerKeysWork { keyHint("⌃⌥⌘N") }
                Spacer(minLength: 8)
                (Text(moveText) + Text(timerInterval: Date()...max(Date(), deadline), countsDown: true))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                Text("·").font(.system(size: 11)).foregroundStyle(Theme.tertiary)
                Button { agents.askInTerminal(request) } label: {
                    Label("Move now", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(askHover ? Color.white : Theme.secondary)
                .onHover { askHover = $0 }
                .help("Claude Code asks in the \(agents.terminalName(for: request)) window running \(agents.folder(for: request)) instead.")
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    private var moveText: String {
        let name = agents.terminalName(for: request)
        return name == "Your terminal" ? "Moves to your terminal in " : "Moves to \(name) in "
    }

    private func keyHint(_ keys: String) -> some View {
        Text(keys)
            .font(.system(size: 10.5))
            .foregroundStyle(Theme.tertiary)
            .fixedSize()
    }
}

/// Bottom edge of a request's text, in its scroll box.
private struct RequestEndKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
