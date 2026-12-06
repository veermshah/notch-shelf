import AppKit
import os

/// A small log kept on this Mac, so a glitch can be traced after the fact.
///
/// Nothing here leaves the Mac. Lines go to the unified log (Console.app, subsystem "GoldenNotch") and
/// to `~/Library/Logs/GoldenNotch/goldennotch.log`, which is capped at about 1 MB with one older file kept.
/// It records what the app did (launch, hiding and showing, displays, sleep and wake, errors, stalls),
/// with app bundle ids at most: never window titles, clipboard contents, file names, questions or keys.
enum Log {
    enum Level: String { case info = "INFO", warn = "WARN", error = "ERROR" }

    private static let logger = Logger(subsystem: "GoldenNotch", category: "app")
    private static let queue = DispatchQueue(label: "GoldenNotch.log", qos: .utility)
    private static let maxBytes = 1_000_000
    private static var handle: FileHandle?
    private static var written = 0
    private static var lastLine = ""
    private static var repeats = 0

    static let folder: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/GoldenNotch", isDirectory: true)
    static var file: URL { folder.appendingPathComponent("goldennotch.log") }
    private static var older: URL { folder.appendingPathComponent("goldennotch.old.log") }
    private static var runningMarker: URL { folder.appendingPathComponent(".running") }

    private static let stamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = .current
        return formatter
    }()

    static func info(_ area: String, _ message: @autoclosure () -> String) { write(.info, area, message()) }
    static func warn(_ area: String, _ message: @autoclosure () -> String) { write(.warn, area, message()) }
    static func error(_ area: String, _ message: @autoclosure () -> String) { write(.error, area, message()) }

    private static func write(_ level: Level, _ area: String, _ message: String) {
        guard !SnapshotMode.isActive else { return }
        let date = Date()
        switch level {
        case .info: logger.info("[\(area, privacy: .public)] \(message, privacy: .public)")
        case .warn: logger.warning("[\(area, privacy: .public)] \(message, privacy: .public)")
        case .error: logger.error("[\(area, privacy: .public)] \(message, privacy: .public)")
        }
        queue.async {
            let body = "\(level.rawValue) [\(area)] \(message)"
            // The same line over and over (a flapping state) is counted instead of filling the file.
            if body == lastLine {
                repeats += 1
                return
            }
            if repeats > 0 { append("\(stamp.string(from: date)) INFO [log] last line repeated \(repeats) more times\n") }
            repeats = 0
            lastLine = body
            append("\(stamp.string(from: date)) \(body)\n")
        }
    }

    /// Call on the log queue.
    private static func append(_ line: String) {
        let manager = FileManager.default
        if handle == nil {
            try? manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if !manager.fileExists(atPath: file.path) {
                manager.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            handle = try? FileHandle(forWritingTo: file)
            written = Int((try? handle?.seekToEnd()) ?? 0)
        }
        guard let data = line.data(using: .utf8) else { return }
        if written + data.count > maxBytes {
            try? handle?.close()
            handle = nil
            try? manager.removeItem(at: older)
            try? manager.moveItem(at: file, to: older)
            manager.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
            handle = try? FileHandle(forWritingTo: file)
            written = 0
        }
        do {
            try handle?.write(contentsOf: data)
            written += data.count
        } catch {
            handle = nil
        }
    }

    /// Waits for queued lines to reach the file (before quitting, or before showing the log).
    static func flush() {
        queue.sync { try? handle?.synchronize() }
    }

    // MARK: Launch, quit and crashes

    /// Call once at launch.
    static func start() {
        guard !SnapshotMode.isActive else { return }
        let manager = FileManager.default
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let crashed = manager.fileExists(atPath: runningMarker.path)
        // When the last run started, so only a crash report written during it is blamed for it.
        let lastStart = (try? manager.attributesOfItem(atPath: runningMarker.path)[.modificationDate]) as? Date
        try? manager.removeItem(at: runningMarker)
        manager.createFile(atPath: runningMarker.path, contents: nil)

        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        Log.info("launch", "GoldenNotch \(version) (\(build)), macOS \(system), \(NSScreen.screens.count) display(s)")
        if crashed {
            let recent = crashReports().first { url in
                guard let lastStart,
                      let written = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
                return written >= lastStart
            }
            let report = recent.map { " Crash report: \($0.lastPathComponent)" } ?? " No crash report from that run (force quit, power loss or restart)."
            Log.error("launch", "The last run did not quit cleanly.\(report)")
        }

        // Objective-C exceptions (a bad index in AppKit, say) end the app; write down why first.
        NSSetUncaughtExceptionHandler { exception in
            let stack = exception.callStackSymbols.prefix(24).joined(separator: "\n    ")
            Log.error("crash", "Uncaught exception \(exception.name.rawValue): \(exception.reason ?? "no reason")\n    \(stack)")
            Log.flush()
        }
        HangWatch.shared.start()
    }

    /// Call when quitting normally.
    static func stop() {
        guard !SnapshotMode.isActive else { return }
        Log.info("launch", "Quit")
        flush()
        try? FileManager.default.removeItem(at: runningMarker)
    }

    /// macOS writes its own crash reports; this finds the newest one for the app.
    static func crashReports() -> [URL] {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("GoldenNotch") && ["ips", "crash", "hang", "diag"].contains($0.pathExtension) }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a > b
            }
    }

    /// Copies the logs and the newest crash reports into one folder on the Desktop and shows it,
    /// so there is a single thing to hand over when something went wrong.
    @discardableResult
    static func exportDiagnostics() -> URL? {
        flush()
        let manager = FileManager.default
        let name = "GoldenNotch Diagnostics " + Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
            + " " + Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)).replacingOccurrences(of: ":", with: ".")
        let target = manager.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/\(name)", isDirectory: true)
        do {
            try manager.createDirectory(at: target, withIntermediateDirectories: true)
            for source in [file, older] where manager.fileExists(atPath: source.path) {
                try? manager.copyItem(at: source, to: target.appendingPathComponent(source.lastPathComponent))
            }
            for report in crashReports().prefix(5) {
                try? manager.copyItem(at: report, to: target.appendingPathComponent(report.lastPathComponent))
            }
            let info = Bundle.main.infoDictionary
            let about = """
            GoldenNotch \(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["CFBundleVersion"] as? String ?? "-"))
            macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
            Displays: \(NSScreen.screens.map { "\(Int($0.frame.width))x\(Int($0.frame.height)) notch \(Int($0.safeAreaInsets.top))" }.joined(separator: ", "))
            Uptime: \(Int(ProcessInfo.processInfo.systemUptime / 3600)) h

            What's in here: the app's own log (what it did, app bundle ids at most) and macOS's crash reports for GoldenNotch.
            No window titles, clipboard contents, file names, questions or keys are logged.
            """
            try about.write(to: target.appendingPathComponent("About.txt"), atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([target])
            return target
        } catch {
            Log.error("log", "Couldn't export diagnostics: \(error.localizedDescription)")
            return nil
        }
    }
}

/// Notices when the main thread stops responding (the notch freezing) and writes down how long.
final class HangWatch {
    static let shared = HangWatch()
    private let queue = DispatchQueue(label: "GoldenNotch.hangwatch", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var pingSentAt: Date?
    private var answered = true
    private var reported = false
    private let lock = NSLock()

    func start() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: 1.0, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.check() }
        timer.resume()
        self.timer = timer
    }

    private func check() {
        lock.lock()
        let wasAnswered = answered
        let sentAt = pingSentAt
        lock.unlock()

        if !wasAnswered, let sentAt {
            let stalled = Date().timeIntervalSince(sentAt)
            // Sleep looks like a stall too; a real hang is seconds, not minutes.
            if stalled > 2, stalled < 120, !reported {
                reported = true
                Log.warn("hang", "The app has not responded for \(String(format: "%.1f", stalled)) s")
            }
            return
        }
        lock.lock()
        answered = false
        pingSentAt = Date()
        lock.unlock()
        let sent = Date()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.answered = true
            self.lock.unlock()
            let took = Date().timeIntervalSince(sent)
            if self.reported || (took > 0.7 && took < 120) {
                Log.warn("hang", "The app stalled for \(String(format: "%.1f", took)) s")
            }
            self.reported = false
        }
    }
}
