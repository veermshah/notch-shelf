import AppKit

/// What's playing in any app (YouTube in Chrome, Safari or Arc, podcasts, Music, Spotify, ...), read
/// through the bundled mediaremote-adapter. Since macOS 15.4 apps can't read Now Playing directly, so the
/// adapter runs inside /usr/bin/perl, which macOS still allows to, and prints updates as JSON lines.
/// Everything stays on this Mac. When the adapter isn't bundled or keeps failing, this stays empty and
/// GoldenNotch falls back to asking Music and Spotify with AppleScript.
final class MediaRemoteSource {
    struct Snapshot: Equatable {
        var bundleID: String
        var title: String
        var artist: String
        var album: String
        var isPlaying: Bool
        var duration: Double?
        var elapsed: Double?
        var elapsedAt: Date
    }

    /// Called on the main thread whenever the snapshot or the artwork changes.
    var onChange: (() -> Void)?
    private(set) var snapshot: Snapshot?
    private(set) var artwork: NSImage?

    private var process: Process?
    private var state: [String: Any] = [:]
    private var buffer = Data()
    private var lastArtworkData: String?
    private var failures = 0
    private var wanted = false
    private let commandQueue = DispatchQueue(label: "goldennotch.mediaremote")
    private var quitObserver: Any?

    private static let perl = URL(fileURLWithPath: "/usr/bin/perl")

    private static var paths: (script: String, framework: String)? {
        guard let script = Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl"),
              let framework = Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework"),
              FileManager.default.fileExists(atPath: framework.path),
              FileManager.default.isExecutableFile(atPath: perl.path) else { return nil }
        return (script.path, framework.path)
    }

    static var isBundled: Bool { paths != nil }

    func start() {
        guard !wanted else { return }
        wanted = true
        failures = 0
        if quitObserver == nil {
            quitObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.process?.terminate() }
        }
        launch()
    }

    func stop() {
        guard wanted else { return }
        wanted = false
        process?.terminate()
        process = nil
        clear()
    }

    // MARK: Commands

    enum Command: Int {
        case playPause = 2
        case next = 4
        case previous = 5
    }

    func send(_ command: Command) {
        run(["send", String(command.rawValue)])
    }

    func seek(to seconds: Double) {
        run(["seek", String(Int64(max(seconds, 0) * 1_000_000))])
    }

    private func run(_ arguments: [String]) {
        guard let paths = Self.paths else { return }
        commandQueue.async {
            let process = Process()
            process.executableURL = Self.perl
            process.arguments = [paths.script, paths.framework] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
    }

    // MARK: Stream

    private func launch() {
        guard wanted, process == nil, let paths = Self.paths else { return }
        let process = Process()
        process.executableURL = Self.perl
        process.arguments = [paths.script, paths.framework, "stream", "--micros", "--debounce=150"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async { self?.consume(data) }
        }
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { self?.ended(ended) }
        }
        do {
            try process.run()
            self.process = process
        } catch {
            failures += 1
        }
    }

    private func ended(_ ended: Process) {
        guard process === ended else { return }
        process = nil
        buffer.removeAll()
        clear()
        guard wanted else { return }
        // Restart after a pause; give up after a few failures in a row (the adapter may not work on
        // this macOS version), and Music and Spotify keep working through AppleScript.
        failures += 1
        Log.warn("media", "The now-playing helper stopped (exit \(ended.terminationStatus)), failure \(failures) of 5")
        guard failures <= 5 else {
            Log.error("media", "The now-playing helper keeps stopping; only Music and Spotify are read until the next launch")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(failures * 2)) { [weak self] in self?.launch() }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty,
                  let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  object["type"] as? String == "data",
                  let payload = object["payload"] as? [String: Any] else { continue }
            if object["diff"] as? Bool == true {
                for (key, value) in payload {
                    if value is NSNull { state.removeValue(forKey: key) } else { state[key] = value }
                }
            } else {
                state = payload
            }
            failures = 0
        }
        rebuild()
    }

    private func rebuild() {
        var next: Snapshot?
        if let title = state["title"] as? String, !title.isEmpty {
            let bundle = (state["parentApplicationBundleIdentifier"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (state["bundleIdentifier"] as? String) ?? ""
            let values = state
            let micros = { (key: String) -> Double? in (values[key] as? NSNumber).map { $0.doubleValue / 1_000_000 } }
            let stamp = micros("timestampEpochMicros").map { Date(timeIntervalSince1970: $0) } ?? Date()
            next = Snapshot(
                bundleID: bundle,
                title: title,
                artist: state["artist"] as? String ?? "",
                album: state["album"] as? String ?? "",
                isPlaying: state["playing"] as? Bool ?? false,
                duration: micros("durationMicros").flatMap { $0 > 0 ? $0 : nil },
                elapsed: micros("elapsedTimeMicros"),
                elapsedAt: stamp
            )
        }
        let artworkString = next == nil ? nil : state["artworkData"] as? String
        var changed = next != snapshot
        if artworkString != lastArtworkData {
            lastArtworkData = artworkString
            artwork = artworkString.flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }.flatMap(NSImage.init(data:))
            changed = true
        }
        snapshot = next
        if changed { onChange?() }
    }

    private func clear() {
        state = [:]
        let had = snapshot != nil || artwork != nil
        snapshot = nil
        artwork = nil
        lastArtworkData = nil
        if had { onChange?() }
    }
}
