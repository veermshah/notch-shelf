import Foundation

/// Adds and removes GoldenNotch's entries in Claude Code's ~/.claude/settings.json.
/// It backs the file up first, changes nothing else in it, and only removes entries it added itself.
enum ClaudeHooksInstaller {
    enum Failure: LocalizedError {
        case unreadable
        case noExecutable

        var errorDescription: String? {
            switch self {
            case .unreadable: return "~/.claude/settings.json isn't valid JSON, so GoldenNotch left it alone."
            case .noExecutable: return "Couldn't find GoldenNotch's own app to point the hooks at."
            }
        }
    }

    static var settingsURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/settings.json")
    }

    /// The hook events GoldenNotch listens to. Matchers only go on events that support them.
    static let events: [(name: String, matcher: String?, timeout: Int)] = [
        ("SessionStart", nil, 10),
        ("UserPromptSubmit", nil, 10),
        ("Notification", nil, 10),
        ("Stop", nil, 10),
        ("SessionEnd", nil, 10),
        ("PermissionRequest", "*", 120),
    ]

    static func command(for event: String) -> String? {
        guard let path = Bundle.main.executablePath else { return nil }
        let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "\(quoted) --agent-hook \(event)"
    }

    static func isOurs(_ handler: Any) -> Bool {
        guard let handler = handler as? [String: Any], let command = handler["command"] as? String else { return false }
        // Hooks added before the rename point at Brimstash.app; they're still ours to update or remove.
        return command.contains("--agent-hook") && (command.contains("GoldenNotch") || command.contains("Brimstash"))
    }

    /// True when our hooks are installed but point at another copy of the app, such as the old Brimstash.app.
    /// Settings then offers Reconnect, which rewrites only our own entries.
    static var pointsElsewhere: Bool {
        guard let path = Bundle.main.executablePath,
              let settings = try? readSettings(), let hooks = settings["hooks"] as? [String: Any] else { return false }
        for groups in hooks.values {
            for group in (groups as? [[String: Any]]) ?? [] {
                for handler in (group["hooks"] as? [Any]) ?? [] where isOurs(handler) {
                    if let command = (handler as? [String: Any])?["command"] as? String, !command.contains(path) { return true }
                }
            }
        }
        return false
    }

    /// The exact entries that Install adds, for the preview in Settings.
    static func entries() throws -> [String: Any] {
        var hooks: [String: Any] = [:]
        for event in events {
            guard let command = command(for: event.name) else { throw Failure.noExecutable }
            var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": event.timeout]]]
            if let matcher = event.matcher { group["matcher"] = matcher }
            hooks[event.name] = [group]
        }
        return hooks
    }

    static func previewText() -> String {
        guard let hooks = try? entries(),
              let data = try? JSONSerialization.data(withJSONObject: ["hooks": hooks], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    static var isInstalled: Bool {
        guard let settings = try? readSettings(), let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { groups in
            (groups as? [[String: Any]])?.contains { group in
                (group["hooks"] as? [Any])?.contains(where: isOurs) ?? false
            } ?? false
        }
    }

    /// Backs up the settings file, then adds GoldenNotch's hooks. Returns where the backup went.
    @discardableResult
    static func install() throws -> URL? {
        var settings = try readSettings()
        let backup = try backUp()
        var hooks = removingOurs(from: settings["hooks"] as? [String: Any] ?? [:])
        for (event, groups) in try entries() {
            var existing = hooks[event] as? [Any] ?? []
            existing.append(contentsOf: groups as? [Any] ?? [])
            hooks[event] = existing
        }
        settings["hooks"] = hooks
        try write(settings)
        return backup
    }

    /// Removes only GoldenNotch's hooks and leaves everything else as it was.
    static func uninstall() throws {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return }
        var settings = try readSettings()
        guard let hooks = settings["hooks"] as? [String: Any] else { return }
        try backUp()
        let cleaned = removingOurs(from: hooks)
        if cleaned.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = cleaned }
        try write(settings)
    }

    // MARK: File

    private static func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return [:] }
        let data = try Data(contentsOf: settingsURL)
        if data.isEmpty { return [:] }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Failure.unreadable }
        return object
    }

    @discardableResult
    private static func backUp() throws -> URL? {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backup = settingsURL.deletingLastPathComponent()
            .appendingPathComponent("settings.json.brimstash-backup-\(formatter.string(from: Date()))")
        try FileManager.default.copyItem(at: settingsURL, to: backup)
        return backup
    }

    private static func write(_ settings: [String: Any]) throws {
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }

    private static func removingOurs(from hooks: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (event, value) in hooks {
            guard let groups = value as? [Any] else {
                result[event] = value
                continue
            }
            var kept: [Any] = []
            for group in groups {
                guard var dict = group as? [String: Any], let handlers = dict["hooks"] as? [Any] else {
                    kept.append(group)
                    continue
                }
                let remaining = handlers.filter { !isOurs($0) }
                if remaining.isEmpty && !handlers.isEmpty { continue }
                dict["hooks"] = remaining
                kept.append(dict)
            }
            if !kept.isEmpty { result[event] = kept }
        }
        return result
    }
}
