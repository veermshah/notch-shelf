import AppKit

/// What is playing in Music or Spotify, read with AppleScript through /usr/bin/osascript.
/// Only asks apps that are already running, so it never launches them.
/// The first time, macOS asks whether Notch Shelf may control that app (Automation permission).
final class NowPlayingService: ObservableObject {
    enum Player: String, CaseIterable {
        case spotify = "Spotify"
        case music = "Music"

        var bundleID: String {
            switch self {
            case .spotify: return "com.spotify.client"
            case .music: return "com.apple.Music"
            }
        }

        var icon: NSImage {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
            return NSImage(systemSymbolName: "music.note", accessibilityDescription: rawValue) ?? NSImage()
        }
    }

    enum Command {
        case playPause
        case next
        case previous

        var script: String {
            switch self {
            case .playPause: return "playpause"
            case .next: return "next track"
            case .previous: return "previous track"
            }
        }
    }

    struct Track: Equatable {
        var player: Player
        var title: String
        var artist: String
        var album: String
        var isPlaying: Bool
        var position: Double?
        var duration: Double?
        var fetchedAt: Date

        func elapsed(at date: Date) -> Double {
            guard let position else { return 0 }
            let extra = isPlaying ? date.timeIntervalSince(fetchedAt) : 0
            return min(position + extra, duration ?? .greatestFiniteMagnitude)
        }
    }

    @Published private(set) var track: Track?
    @Published private(set) var permissionDenied = false

    private let queue = DispatchQueue(label: "notchshelf.nowplaying")
    private var timer: Timer?
    private var interval: TimeInterval = 4
    private var inFlight = false

    func start() {
        schedule(every: 4)
        refresh()
    }

    /// Polls faster while the Media tab is open.
    func setFastPolling(_ fast: Bool) {
        let wanted: TimeInterval = fast ? 1.5 : 4
        guard wanted != interval else { return }
        schedule(every: wanted)
        if fast { refresh() }
    }

    func send(_ command: Command) {
        guard let player = track?.player else { return }
        let source = "tell application \"\(player.rawValue)\" to \(command.script)"
        queue.async { [weak self] in
            _ = Self.runAppleScript(source)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self?.refresh()
            }
        }
    }

    func refresh() {
        guard Prefs.showMusic else {
            if track != nil { track = nil }
            return
        }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let players = Player.allCases.filter { running.contains($0.bundleID) }
        guard !players.isEmpty else {
            if track != nil { track = nil }
            return
        }
        guard !inFlight else { return }
        inFlight = true

        queue.async { [weak self] in
            var best: Track?
            var denied = false
            for player in players {
                let result = Self.query(player)
                if result.denied { denied = true }
                guard let found = result.track else { continue }
                if found.isPlaying {
                    best = found
                    break
                }
                if best == nil { best = found }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                self.permissionDenied = denied && best == nil
                if self.track != best { self.track = best }
            }
        }
    }

    private func schedule(every seconds: TimeInterval) {
        interval = seconds
        timer?.invalidate()
        let newTimer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        newTimer.tolerance = seconds * 0.2
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    // MARK: AppleScript

    private static func query(_ player: Player) -> (track: Track?, denied: Bool) {
        let durationExpression = player == .spotify ? "((duration of t) / 1000)" : "(duration of t)"
        let source = """
        tell application "\(player.rawValue)"
            set s to player state as string
            if s is "stopped" then return s
            set t to current track
            return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (player position as string) & linefeed & (\(durationExpression) as string)
        end tell
        """
        let result = runAppleScript(source)
        if result.status != 0 {
            // -1743 means the user said no to Automation access.
            return (nil, result.error.contains("-1743"))
        }
        let lines = result.output.components(separatedBy: "\n")
        guard lines.count >= 4, lines[0] != "stopped" else { return (nil, false) }
        let track = Track(
            player: player,
            title: lines[1],
            artist: lines[2],
            album: lines[3],
            isPlaying: lines[0] == "playing",
            position: lines.count > 4 ? parseNumber(lines[4]) : nil,
            duration: lines.count > 5 ? parseNumber(lines[5]) : nil,
            fetchedAt: Date()
        )
        return (track, false)
    }

    private static func parseNumber(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private static func runAppleScript(_ source: String) -> (output: String, status: Int32, error: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        do {
            try process.run()
        } catch {
            return ("", -1, error.localizedDescription)
        }
        let outData = output.fileHandleForReading.readDataToEndOfFile()
        let errData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .newlines) ?? ""
        let errorText = String(data: errData, encoding: .utf8) ?? ""
        return (text, process.terminationStatus, errorText)
    }
}
