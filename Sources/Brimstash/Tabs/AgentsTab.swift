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
                    CardTitle(text: "Coding agents", symbol: "terminal")
                    HintText(text: "See what Claude Code is doing, and approve or deny its requests from the notch. It works through a few hooks in Claude Code's settings, which you can review before they're added.")
                    Button("Set Up in Settings", action: openSettings)
                        .buttonStyle(PillButtonStyle(prominent: true))
                }
            }
        } else if let request = agents.requests.first {
            RequestCard(request: request, more: agents.requests.count - 1, agents: agents)
        } else {
            NotchCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "Coding agents", symbol: "terminal")
                        .frame(height: 16)
                    if agents.sessions.isEmpty {
                        HintText(text: "No Claude Code sessions yet. Start one in your terminal and it shows up here.")
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 4) {
                                ForEach(agents.sessions.sorted { $0.updatedAt > $1.updatedAt }) { session in
                                    SessionRow(session: session) { agents.focus(session) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct SessionRow: View {
    let session: AgentCenter.Session
    var focus: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: focus) {
            HStack(spacing: 10) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(session.project)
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

    private var color: Color {
        switch session.state {
        case .working: return ActivityTint.purple.color()
        case .waiting: return ActivityTint.orange.color()
        case .idle: return ActivityTint.green.color()
        }
    }
}

private struct RequestCard: View {
    let request: AgentCenter.Request
    let more: Int
    @ObservedObject var agents: AgentCenter

    var body: some View {
        NotchCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(ActivityTint.orange.color())
                    Text("\(request.project) wants to use \(request.tool)")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    if more > 0 {
                        Text("+\(more) more")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                // The whole command or path, scrollable, never cut short.
                ScrollView(.vertical) {
                    Text(request.detail.isEmpty ? request.tool : request.detail)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.35)))
                HStack(spacing: 8) {
                    Button("Allow Once") { agents.decide(request, .allow) }
                        .buttonStyle(PillButtonStyle(prominent: true, tint: ActivityTint.green.color()))
                    Button("Deny") { agents.decide(request, .deny) }
                        .buttonStyle(PillButtonStyle())
                    Spacer()
                    Button("Ask in Terminal") { agents.askInTerminal(request) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .help("Let Claude Code ask in its own terminal instead")
                }
            }
        }
    }
}
