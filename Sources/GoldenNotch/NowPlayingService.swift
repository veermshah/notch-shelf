import AppKit
import CoreImage

/// What is playing. Music and Spotify are read with AppleScript through /usr/bin/osascript (lyrics, artwork,
/// seeking); every other app, like YouTube in a browser, comes from the bundled mediaremote-adapter
/// (see MediaRemoteSource). AppleScript only asks apps that are already running, so it never launches them.
/// The first time, macOS asks whether GoldenNotch may control that app (Automation permission).
final class NowPlayingService: ObservableObject {
    struct Player: Equatable {
        let bundleID: String
        let name: String

        static let spotify = Player(bundleID: "com.spotify.client", name: "Spotify")
        static let music = Player(bundleID: "com.apple.Music", name: "Music")
        /// The players GoldenNotch reads with AppleScript.
        static let scriptable: [Player] = [.spotify, .music]

        var rawValue: String { name }
        var isScriptable: Bool { Self.scriptable.contains(self) }
        /// The word stored in the "ignored players" setting.
        var ignoreKey: String {
            switch bundleID {
            case Self.spotify.bundleID: return "spotify"
            case Self.music.bundleID: return "music"
            default: return "other"
            }
        }

        static func app(_ bundleID: String) -> Player {
            if let known = scriptable.first(where: { $0.bundleID == bundleID }) { return known }
            var name = bundleID
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                name = FileManager.default.displayName(atPath: url.path)
                if name.hasSuffix(".app") { name.removeLast(4) }
            }
            return Player(bundleID: bundleID, name: name)
        }

        var icon: NSImage {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
            return NSImage(systemSymbolName: "music.note", accessibilityDescription: name) ?? NSImage()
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

    enum Source { case appleScript, mediaRemote }

    struct Track: Equatable {
        var player: Player
        var title: String
        var artist: String
        var album: String
        var isPlaying: Bool
        var position: Double?
        var duration: Double?
        var fetchedAt: Date
        var source: Source = .appleScript

        /// Identifies the song, so artwork and lyrics are fetched once per song.
        var songKey: String { "\(player.rawValue)|\(title)|\(artist)|\(album)" }

        func elapsed(at date: Date) -> Double {
            guard let position else { return 0 }
            let extra = isPlaying ? date.timeIntervalSince(fetchedAt) : 0
            return min(position + extra, duration ?? .greatestFiniteMagnitude)
        }
    }

    @Published private(set) var track: Track?
    @Published private(set) var permissionDenied = false
    /// Album art: read from Music on this Mac, or (only if you turn it on) downloaded from Spotify's image server.
    @Published private(set) var artwork: NSImage?
    /// A color picked from the album art, used to tint the progress bar and the equalizer.
    @Published private(set) var accent: NSColor?
    /// Lyrics stored with the song in Apple Music, when it has them.
    @Published private(set) var lyrics: String?

    private var artworkKey: String?
    private lazy var imageSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()

    private let queue = DispatchQueue(label: "brimstash.nowplaying")
    private var timer: Timer?
    private var interval: TimeInterval = 4
    private var inFlight = false
    /// The last answer from Music or Spotify over AppleScript.
    private var scriptTrack: Track?
    /// Every other app, through the bundled mediaremote-adapter.
    private let mediaRemote = MediaRemoteSource()

    func start() {
        mediaRemote.onChange = { [weak self] in self?.publish() }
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
        guard let current = track else { return }
        if current.source == .mediaRemote {
            switch command {
            case .playPause: mediaRemote.send(.playPause)
            case .next: mediaRemote.send(.next)
            case .previous: mediaRemote.send(.previous)
            }
            return
        }
        let player = current.player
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
            mediaRemote.stop()
            scriptTrack = nil
            if track != nil { track = nil }
            updateExtras(for: nil)
            return
        }
        mediaRemote.start()
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let ignored = Prefs.ignoredPlayers
        let players = Player.scriptable.filter { running.contains($0.bundleID) && !ignored.contains($0.ignoreKey) }
        guard !players.isEmpty else {
            scriptTrack = nil
            publish()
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
                self.scriptTrack = best
                self.publish()
                self.permissionDenied = denied && self.track == nil
            }
        }
    }

    /// Picks what to show: Music and Spotify come from AppleScript when it answers (lyrics, seeking);
    /// anything else that's playing, like a YouTube video, comes from the adapter.
    private func publish() {
        let best = choose(script: scriptTrack, remote: remoteTrack())
        // The last song's words go first, or they'd be shown for this one until its own have been read.
        if best?.songKey != track?.songKey, lyrics != nil { lyrics = nil }
        if track != best { track = best }
        updateExtras(for: best)
    }

    private func choose(script: Track?, remote: Track?) -> Track? {
        guard let remote else { return script }
        if remote.player.isScriptable { return script ?? remote }
        guard let script else { return remote }
        if script.isPlaying && !remote.isPlaying { return script }
        return remote
    }

    private func remoteTrack() -> Track? {
        guard let snap = mediaRemote.snapshot, !snap.bundleID.isEmpty else { return nil }
        let player = Player.app(snap.bundleID)
        guard !Prefs.ignoredPlayers.contains(player.ignoreKey) else { return nil }
        let now = Date()
        let position = snap.elapsed.map { $0 + (snap.isPlaying ? max(now.timeIntervalSince(snap.elapsedAt), 0) : 0) }
        return Track(
            player: player,
            title: snap.title,
            artist: snap.artist,
            album: snap.album,
            isPlaying: snap.isPlaying,
            position: position,
            duration: snap.duration,
            fetchedAt: now,
            source: .mediaRemote
        )
    }

    /// Jumps to a point in the song, in seconds.
    func seek(to seconds: Double) {
        guard let current = track else { return }
        if current.source == .mediaRemote {
            track?.position = max(seconds, 0)
            track?.fetchedAt = Date()
            mediaRemote.seek(to: seconds)
            return
        }
        let source = "tell application \"\(current.player.rawValue)\" to set player position to \(Int(max(seconds, 0)))"
        track?.position = max(seconds, 0)
        track?.fetchedAt = Date()
        queue.async { [weak self] in
            _ = Self.runAppleScript(source)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.refresh() }
        }
    }

    // MARK: Artwork and lyrics

    private func updateExtras(for track: Track?) {
        guard let track else {
            artworkKey = nil
            if artwork != nil { artwork = nil }
            if accent != nil { accent = nil }
            if lyrics != nil { lyrics = nil }
            return
        }
        if track.source == .mediaRemote {
            // The adapter sends the artwork itself (a video thumbnail for YouTube); it can arrive after the title.
            artworkKey = track.songKey
            if lyrics != nil { lyrics = nil }
            let image = mediaRemote.artwork
            if image !== artwork {
                artwork = image
                accent = image.flatMap(Self.accentColor)
            }
            return
        }
        guard track.songKey != artworkKey else { return }
        artworkKey = track.songKey
        let key = track.songKey
        let player = track.player
        queue.async { [weak self] in
            guard let self else { return }
            var image: NSImage?
            var lyrics: String?
            if player == .music {
                image = Self.musicArtwork()
                lyrics = Self.musicLyrics()
            } else if player == .spotify, Prefs.spotifyArtwork, let url = Self.spotifyArtworkURL() {
                image = self.download(url)
            }
            let accent = image.flatMap(Self.accentColor)
            DispatchQueue.main.async {
                guard self.artworkKey == key else { return }
                self.artwork = image
                self.accent = accent
                self.lyrics = lyrics
            }
        }
    }

    private static func musicArtwork() -> NSImage? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("brimstash-artwork-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let source = """
        tell application "Music"
            if (count of artworks of current track) is 0 then return "none"
            set artData to raw data of artwork 1 of current track
        end tell
        set f to open for access (POSIX file "\(file.path)") with write permission
        set eof f to 0
        write artData to f
        close access f
        return "ok"
        """
        let result = runAppleScript(source)
        guard result.status == 0, result.output == "ok" else { return nil }
        return NSImage(contentsOf: file)
    }

    private static func musicLyrics() -> String? {
        let result = runAppleScript("tell application \"Music\" to get lyrics of current track")
        guard result.status == 0 else { return nil }
        let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text == "missing value" ? nil : text
    }

    private static func spotifyArtworkURL() -> URL? {
        let result = runAppleScript("tell application \"Spotify\" to get artwork url of current track")
        guard result.status == 0,
              let url = URL(string: result.output.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https",
              let host = url.host?.lowercased(),
              host == "i.scdn.co" || host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com") else {
            return nil
        }
        return url
    }

    /// Runs on the background queue; waits for the download.
    private func download(_ url: URL) -> NSImage? {
        final class Box: @unchecked Sendable { var data: Data? }
        let semaphore = DispatchSemaphore(value: 0)
        let box = Box()
        imageSession.dataTask(with: url) { data, _, _ in
            box.data = data
            semaphore.signal()
        }.resume()
        _ = semaphore.wait(timeout: .now() + 15)
        return box.data.flatMap { NSImage(data: $0) }
    }

    /// The average color of the album art, made bright and saturated enough to read on black.
    static func accentColor(_ image: NSImage) -> NSColor? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: input,
            kCIInputExtentKey: CIVector(cgRect: input.extent),
        ]), let output = filter.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        context.render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        let base = NSColor(
            srgbRed: CGFloat(pixel[0]) / 255,
            green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255,
            alpha: 1
        )
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        if saturation < 0.08 {
            return NSColor(white: 0.92, alpha: 1)
        }
        return NSColor(hue: hue, saturation: max(saturation, 0.55), brightness: max(brightness, 0.85), alpha: 1)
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

// MARK: Sample data for rendered screenshots

extension NowPlayingService {
    func preview(track sample: Track, artwork art: NSImage?, accent color: NSColor?, lyrics words: String?) {
        track = sample
        artwork = art
        accent = color
        lyrics = words
        permissionDenied = false
    }
}
