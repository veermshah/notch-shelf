import AppKit

/// Claude Code sessions and their permission requests, as reported by the hooks over the local socket.
@MainActor
final class AgentCenter: ObservableObject {
    enum State: String {
        case working, waiting, idle

        var title: String {
            switch self {
            case .working: return "Working"
            case .waiting: return "Needs you"
            case .idle: return "Done"
            }
        }
    }

    struct Session: Identifiable, Equatable {
        let id: String
        var project: String
        var folder: String
        var state: State
        var updatedAt: Date
        var terminal: String?
        var startedAt = Date()
    }

    enum Decision { case allow, deny }

    struct Request: Identifiable {
        let id = UUID()
        let sessionID: String
        let project: String
        let tool: String
        let detail: String
        let receivedAt: Date
        let respond: (Data?) -> Void
    }

    @Published private(set) var sessions: [Session] = []
    @Published private(set) var requests: [Request] = [] {
        didSet { if requests.first?.id != oldValue.first?.id { firstSince = Date() } }
    }
    /// When the request that is waiting now came to the front.
    private(set) var firstSince = Date.distantPast
    /// One that only just came up isn't what you meant to answer: the second half of a double click, or a second
    /// press of the shortcut, was for the one before.
    var canBeAnswered: Bool { Date().timeIntervalSince(firstSince) > 0.7 }
    /// Whether Control-Option-Command-Y and -N are registered to answer the first request.
    @Published var answerKeysWork = true

    /// Something changed that the closed notch may show.
    var onChange: (() -> Void)?
    /// A permission request arrived: open the notch on the Agents tab.
    var onRequest: (() -> Void)?
    /// A session finished its turn.
    var onDone: ((Session) -> Void)?

    private let bridge = AgentBridge()

    var isListening: Bool { bridge.isRunning }

    init() {
        bridge.handler = { [weak self] message, reply in
            guard let self else {
                reply(nil)
                return
            }
            self.handle(message, reply: reply)
        }
    }

    /// Listens only while the feature is on.
    func update() {
        if Prefs.agentsEnabled {
            bridge.start()
        } else {
            bridge.stop()
            for request in requests { request.respond(nil) }
            requests = []
            sessions = []
            onChange?()
        }
    }

    var working: [Session] { sessions.filter { $0.state == .working } }

    // MARK: Hook messages

    private func handle(_ message: [String: Any], reply: @escaping (Data?) -> Void) {
        let event = (message["hook_event_name"] as? String) ?? (message["brimstash_event"] as? String) ?? ""
        let sessionID = message["session_id"] as? String ?? "unknown"
        let folder = message["cwd"] as? String ?? ""
        let terminal = message["brimstash_terminal"] as? String
        pruneOld()

        switch event {
        case "PermissionRequest":
            upsert(sessionID, folder: folder, terminal: terminal, state: .waiting)
            let tool = message["tool_name"] as? String ?? "Tool"
            let request = Request(
                sessionID: sessionID,
                project: Self.projectName(folder),
                tool: tool,
                detail: Self.describe(tool: tool, input: message["tool_input"]),
                receivedAt: Date(),
                respond: reply
            )
            requests.append(request)
            Log.info("agents", "Permission request for \(tool) (\(request.detail.count) characters), \(requests.count) waiting")
            onRequest?()
            // Not answered in time: give no answer, so the terminal asks instead.
            let id = request.id
            DispatchQueue.main.asyncAfter(deadline: .now() + Prefs.agentsTimeout) { [weak self] in
                self?.resolve(id, with: nil)
            }
            onChange?()
            return
        case "UserPromptSubmit", "PreToolUse", "PostToolUse":
            upsert(sessionID, folder: folder, terminal: terminal, state: .working)
        case "Notification":
            let kind = message["notification_type"] as? String ?? ""
            upsert(sessionID, folder: folder, terminal: terminal, state: kind == "idle_prompt" ? .idle : .waiting)
        case "Stop":
            let wasWorking = sessions.first(where: { $0.id == sessionID })?.state == .working
            upsert(sessionID, folder: folder, terminal: terminal, state: .idle)
            if wasWorking, let session = sessions.first(where: { $0.id == sessionID }) { onDone?(session) }
        case "SessionStart":
            upsert(sessionID, folder: folder, terminal: terminal, state: .idle)
        case "SessionEnd":
            sessions.removeAll { $0.id == sessionID }
        default:
            break
        }
        reply(nil)
        onChange?()
    }

    private func upsert(_ id: String, folder: String, terminal: String?, state: State) {
        if let index = sessions.firstIndex(where: { $0.id == id }) {
            sessions[index].state = state
            sessions[index].updatedAt = Date()
            if !folder.isEmpty {
                sessions[index].folder = folder
                sessions[index].project = Self.projectName(folder)
            }
            if let terminal { sessions[index].terminal = terminal }
        } else {
            sessions.append(Session(id: id, project: Self.projectName(folder), folder: folder, state: state, updatedAt: Date(), terminal: terminal))
        }
    }

    /// Sessions quiet for hours are probably closed without a SessionEnd.
    private func pruneOld() {
        let cutoff = Date().addingTimeInterval(-3 * 3600)
        sessions.removeAll { $0.updatedAt < cutoff && $0.state != .working }
    }

    // MARK: Answers

    func decide(_ request: Request, _ decision: Decision) {
        let body = Self.answer(decision)
        Log.info("agents", "You chose \(decision == .allow ? "Allow Once" : "Deny") for \(request.tool)")
        resolve(request.id, with: try? JSONSerialization.data(withJSONObject: body))
    }

    /// The answer Claude Code reads for a permission request.
    static func answer(_ decision: Decision) -> [String: Any] {
        switch decision {
        case .allow:
            return ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]]
        case .deny:
            return ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "deny", "message": "Denied in GoldenNotch."]]]
        }
    }

    /// No answer from GoldenNotch: Claude Code shows its own prompt in the terminal.
    func askInTerminal(_ request: Request) {
        resolve(request.id, with: nil)
    }

    private func resolve(_ id: UUID, with data: Data?) {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
        let request = requests.remove(at: index)
        let waited = Int(Date().timeIntervalSince(request.receivedAt))
        Log.info("agents", data == nil ? "No answer sent for \(request.tool) after \(waited) s: Claude Code asks in the terminal" : "Answer sent for \(request.tool) after \(waited) s")
        request.respond(data)
        if data != nil, let session = sessions.firstIndex(where: { $0.id == request.sessionID }) {
            sessions[session].state = .working
            sessions[session].updatedAt = Date()
        }
        onChange?()
    }

    /// Brings the terminal the session runs in to the front, when we know which app it is.
    func focus(_ session: Session) {
        guard let terminal = session.terminal else { return }
        let ids = Self.bundleIDs(forTerminal: terminal)
        for id in ids {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                app.activate(options: [])
                return
            }
        }
    }

    // MARK: Helpers

    /// What the closed notch can show of a command. A chain (&&, ||, ;, |), several lines, or anything
    /// too long to fit is not "shown": the notch gives its first part and how much more there is,
    /// and the keyboard Allow opens the panel to show it all instead of approving.
    struct Review {
        let shown: Bool
        let first: String
        let more: String?
    }

    /// The narrowest the command's line gets in the closed notch, and the smallest its text gets to fit in it.
    static let lineWidth: CGFloat = 300
    static let smallestScale: CGFloat = 0.74

    /// Whether all of it can be read there. By width, not by letters: some are twice as wide as others.
    private static func fitsOneLine(_ text: String) -> Bool {
        let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
        return (text as NSString).size(withAttributes: [.font: font]).width * smallestScale <= lineWidth
    }

    static func review(_ detail: String, maxChars: Int = 64) -> Review {
        let text = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        // Characters that don't show but change what runs or how it reads (carriage returns, zero-width
        // and right-to-left marks, other control codes) mean the one-line view can't be trusted.
        let hidden = text.unicodeScalars.contains { scalar in
            if scalar == "\n" { return false }
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: return true
            default: return false
            }
        }
        if hidden {
            let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return Review(shown: false, first: CommandLook.visible(String(first.prefix(maxChars))), more: "+ hidden characters")
        }
        // "\r\n" is one Character in Swift, so split on anything that is a line break.
        let lines = text.split(whereSeparator: \.isNewline)
        if lines.count > 1 {
            let extra = lines.count - 1
            return Review(shown: false, first: String(lines[0]), more: "+ \(extra) more line\(extra == 1 ? "" : "s")")
        }
        let separators = ["&&", "||", ";", "|"]
        var parts = [text]
        for separator in separators {
            parts = parts.flatMap { $0.components(separatedBy: separator) }
        }
        parts = parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // Also a single "&", which none of those are.
        let joints = CommandLook.pieces(text).filter { $0.role == .joint }.count
        if parts.count > 1 || joints > 0 {
            let extra = max(parts.count - 1, joints)
            if parts.count == 1 { return Review(shown: false, first: text, more: "+ more") }
            return Review(shown: false, first: parts[0], more: "+ \(extra) more command\(extra == 1 ? "" : "s")")
        }
        if text.count > maxChars || !fitsOneLine(text) {
            return Review(shown: false, first: text, more: "+ more")
        }
        return Review(shown: true, first: text, more: nil)
    }

    /// The session's name, with "(2)" on the later one when two share a project folder name.
    func label(forSession id: String) -> String {
        guard let session = sessions.first(where: { $0.id == id }) else { return "Claude Code" }
        let same = sessions.filter { $0.project == session.project }.sorted { $0.startedAt < $1.startedAt }
        guard same.count > 1, let index = same.firstIndex(where: { $0.id == id }), index > 0 else { return session.project }
        return "\(session.project) (\(index + 1))"
    }

    func label(for request: Request) -> String {
        sessions.contains(where: { $0.id == request.sessionID }) ? label(forSession: request.sessionID) : request.project
    }

    /// The terminal app's own name ("Ghostty"), or "Your terminal" when we can't tell.
    func terminalName(for request: Request) -> String {
        guard let terminal = sessions.first(where: { $0.id == request.sessionID })?.terminal else { return "Your terminal" }
        for id in Self.bundleIDs(forTerminal: terminal) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            }
        }
        return "Your terminal"
    }

    func folder(for request: Request) -> String {
        sessions.first(where: { $0.id == request.sessionID })?.folder ?? request.project
    }

    /// What a tool request means, in plain words.
    static func verb(for tool: String) -> String {
        switch tool {
        case "Bash": return "wants to run a command"
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return "wants to edit a file"
        case "Read", "Glob", "Grep": return "wants to read files"
        case "WebFetch", "WebSearch": return "wants to go online"
        default: return "wants to use \(tool)"
        }
    }

    static func projectName(_ folder: String) -> String {
        let name = URL(fileURLWithPath: folder).lastPathComponent
        return name.isEmpty ? "Claude Code" : name
    }

    /// The whole command or path, never cut short; long ones scroll in the notch.
    static func describe(tool: String, input: Any?) -> String {
        guard let input = input as? [String: Any] else { return "" }
        if let command = input["command"] as? String {
            return command + others(in: input, than: ["command", "description", "timeout", "run_in_background"])
        }
        if let key = ["file_path", "notebook_path", "path"].first(where: { input[$0] is String }), let path = input[key] as? String {
            // A file change shows what gets written, not just where.
            var text = path, told: Set<String> = [key]
            if let source = ["content", "new_source"].first(where: { input[$0] is String }), let content = input[source] as? String {
                text += "\n\nWrites:\n" + clip(content)
                told.insert(source)
            }
            if let old = input["old_string"] as? String, let new = input["new_string"] as? String {
                text += "\n\nReplaces:\n" + clip(old) + "\n\nWith:\n" + clip(new)
                told.formUnion(["old_string", "new_string"])
            }
            if let edits = input["edits"] as? [[String: Any]] {
                for (index, edit) in edits.enumerated() {
                    let old = edit["old_string"] as? String ?? ""
                    let new = edit["new_string"] as? String ?? ""
                    text += "\n\nChange \(index + 1) replaces:\n" + clip(old) + "\n\nWith:\n" + clip(new)
                    text += others(in: edit, than: ["old_string", "new_string"])
                }
                told.insert("edits")
            }
            return text + others(in: input, than: told)
        }
        if let url = input["url"] as? String { return url + others(in: input, than: ["url"]) }
        if let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return ""
    }

    /// Anything else the tool was given rides along, so nothing is approved unseen.
    private static func others(in input: [String: Any], than told: Set<String>) -> String {
        let rest = input.filter { !told.contains($0.key) }
        guard !rest.isEmpty else { return "" }
        return "\n\nAlso sent with it:\n" + clip(pretty(rest) ?? "Something that can't be shown here. Answer in the terminal to see it.")
    }

    private static func pretty(_ object: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Very large file contents are shortened here, and then count as not fully shown.
    private static func clip(_ text: String, limit: Int = 6_000) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "\n… \(text.count - limit) more characters not shown here. Answer in the terminal to see all of it."
    }

    static func bundleIDs(forTerminal terminal: String) -> [String] {
        if terminal.contains(".") { return [terminal] }
        switch terminal {
        case "Apple_Terminal": return ["com.apple.Terminal"]
        case "iTerm.app": return ["com.googlecode.iterm2"]
        case "vscode": return ["com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"]
        case "WarpTerminal": return ["dev.warp.Warp-Stable"]
        case "ghostty": return ["com.mitchellh.ghostty"]
        case "WezTerm": return ["com.github.wez.wezterm"]
        default: return []
        }
    }

    // MARK: Sample data for rendered screenshots

    func preview(sessions sample: [Session], request: (tool: String, detail: String)?, receivedAgo: TimeInterval = 0) {
        sessions = sample
        if let request, let first = sample.first {
            requests = [Request(sessionID: first.id, project: first.project, tool: request.tool, detail: request.detail, receivedAt: Date().addingTimeInterval(-receivedAgo), respond: { _ in })]
        }
    }
}
