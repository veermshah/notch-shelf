import Foundation

/// How much you've used Claude Code today and over the last 7 days, read from the logs Claude Code keeps
/// on this Mac (~/.claude/projects), plus your plan's session and weekly limits, the percentages Claude
/// Code shows in /usage. Those limits are shared by the Claude app, Cowork, Claude in Chrome and Claude
/// Code. They're read the way Claude Code reads them: with the sign-in Claude Code saved in your
/// Keychain, from api.anthropic.com. That request isn't documented by Anthropic, so it may stop working
/// after a Claude Code update; then the percentages are just left out. The sign-in is never stored or logged.
final class ClaudeUsage: ObservableObject {
    static let shared = ClaudeUsage()

    struct Day: Identifiable, Equatable {
        let date: Date
        var replies = 0
        var input = 0
        var output = 0
        var cacheWrite = 0
        var cacheRead = 0
        var id: Date { date }
        /// Tokens Claude read and wrote, not counting cheap cache reads.
        var tokens: Int { input + output + cacheWrite }
    }

    /// The last 7 days, oldest first; the last one is today.
    @Published private(set) var days: [Day] = []
    @Published private(set) var found = false

    /// Your plan's limits, as fractions used (0.42 is 42%), with when each resets.
    struct Limits: Equatable {
        var session: Double?
        var sessionResets: Date?
        var week: Double?
        var weekResets: Date?
        var fetchedAt: Date
    }

    @Published private(set) var limits: Limits?
    /// Why the limits can't be shown, in a sentence, or nil.
    @Published private(set) var limitsProblem: String?
    private var lastLimitsTry = Date.distantPast
    private var limitsPausedUntil = Date.distantPast
    private var limitsRunning = false

    var today: Day? { days.last }
    var week: Day {
        days.reduce(into: Day(date: Date())) { total, day in
            total.replies += day.replies
            total.input += day.input
            total.output += day.output
            total.cacheWrite += day.cacheWrite
            total.cacheRead += day.cacheRead
        }
    }

    private struct Entry {
        let date: Date
        let input: Int, output: Int, cacheWrite: Int, cacheRead: Int
    }

    private struct FileCache {
        var size: Int
        var entries: [String: Entry]
    }

    private let queue = DispatchQueue(label: "goldennotch.claude-usage", qos: .utility)
    private var files: [String: FileCache] = [:]
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        guard !SnapshotMode.isActive else { return }
        refreshLimits(minInterval: 300)
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.scan()
            DispatchQueue.main.async {
                if self.days != result.days { self.days = result.days }
                if self.found != result.found { self.found = result.found }
            }
        }
    }

    // MARK: Plan limits

    /// What the closed notch shows: "42% · 18%" (session · week), or today's Claude Code tokens.
    var notchText: String? {
        if let limits, limits.session != nil || limits.week != nil {
            return [limits.session, limits.week].compactMap { $0 }.map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " · ")
        }
        if found, let today, today.tokens > 0 { return Self.short(today.tokens) }
        return nil
    }

    /// The fuller of the two limits, 0 to 1, or 0 when unknown.
    var topLimit: Double { max(limits?.session ?? 0, limits?.week ?? 0) }

    /// Reads the session and weekly limits at most once per `minInterval` seconds.
    func refreshLimits(minInterval: TimeInterval) {
        guard !SnapshotMode.isActive else { return }
        guard Prefs.claudeLimits else {
            if limits != nil { limits = nil }
            limitsProblem = nil
            return
        }
        let now = Date()
        guard !limitsRunning, now.timeIntervalSince(lastLimitsTry) >= minInterval, now >= limitsPausedUntil else { return }
        limitsRunning = true
        lastLimitsTry = now
        queue.async { [weak self] in
            let result = Self.fetchLimits()
            DispatchQueue.main.async {
                guard let self else { return }
                self.limitsRunning = false
                switch result {
                case .ok(let limits):
                    self.limits = limits
                    self.limitsProblem = nil
                case .noSignIn(let reason):
                    self.limits = nil
                    self.limitsProblem = reason
                    // Don't ask the Keychain again for a while if it said no.
                    self.limitsPausedUntil = Date().addingTimeInterval(3600)
                case .expired:
                    self.limits = nil
                    self.limitsProblem = "Claude Code's sign-in has expired. Open Claude Code once to refresh it."
                case .busy:
                    self.limitsPausedUntil = Date().addingTimeInterval(900)
                case .failed(let reason):
                    if let old = self.limits, Date().timeIntervalSince(old.fetchedAt) > 3600 { self.limits = nil }
                    self.limitsProblem = reason
                }
            }
        }
    }

    private enum LimitsResult {
        case ok(Limits)
        case noSignIn(String)
        case expired
        case busy
        case failed(String)
    }

    /// Runs on the background queue.
    private static func fetchLimits() -> LimitsResult {
        guard let token = readToken() else {
            return .noSignIn("Sign in to Claude Code on this Mac to see your plan's limits.")
        }
        guard let url = URL(string: "https://api.anthropic.com/api/oauth/usage") else { return .failed("") }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("GoldenNotch", forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        final class Reply: @unchecked Sendable {
            var data: Data?
            var status = 0
        }
        let done = DispatchSemaphore(value: 0)
        let reply = Reply()
        session.dataTask(with: request) { data, response, _ in
            reply.data = data
            reply.status = (response as? HTTPURLResponse)?.statusCode ?? 0
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 15)
        let body = reply.data
        let status = reply.status

        switch status {
        case 200: break
        case 401, 403: return .expired
        case 429: return .busy
        case 0: return .failed("Couldn't reach Anthropic to read your plan's limits.")
        default: return .failed("Anthropic didn't return your plan's limits (error \(status)).")
        }
        guard let body, let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return .failed("Anthropic's answer about your plan's limits wasn't readable.")
        }
        func window(_ name: String) -> (Double?, Date?) {
            guard let part = object[name] as? [String: Any] else { return (nil, nil) }
            let used = (part["utilization"] as? NSNumber).map { $0.doubleValue / 100 }
            let resets = (part["resets_at"] as? String).flatMap { isoFull.date(from: $0) ?? isoPlain.date(from: $0) }
            return (used, resets)
        }
        let session5 = window("five_hour")
        let week7 = window("seven_day")
        guard session5.0 != nil || week7.0 != nil else {
            return .failed("Anthropic's answer didn't include your plan's limits.")
        }
        return .ok(Limits(session: session5.0, sessionResets: session5.1, week: week7.0, weekResets: week7.1, fetchedAt: Date()))
    }

    /// Claude Code's saved sign-in: CLAUDE_CODE_OAUTH_TOKEN, else its Keychain item (read with
    /// /usr/bin/security, as Claude Code itself does), else ~/.claude/.credentials.json.
    /// Returns nil when there's none or it has expired. Kept in memory only for the one request.
    private static func readToken() -> String? {
        if let token = ProcessInfo.processInfo.environment["CLAUDE_CODE_OAUTH_TOKEN"], !token.isEmpty { return token }
        var blob: Data?
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        if (try? process.run()) != nil {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if process.terminationStatus == 0, !data.isEmpty { blob = data }
        }
        if blob == nil {
            let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/.credentials.json")
            blob = try? Data(contentsOf: file)
        }
        guard let blob,
              let object = try? JSONSerialization.jsonObject(with: blob) as? [String: Any],
              let oauth = object["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        if let expires = (oauth["expiresAt"] as? NSNumber)?.doubleValue, expires > 0,
           Date(timeIntervalSince1970: expires / 1000) < Date() {
            return nil
        }
        return token
    }

    static var folders: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var list: [URL] = []
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !custom.isEmpty {
            list += custom.split(separator: ",").map { URL(fileURLWithPath: String($0)).appendingPathComponent("projects") }
        }
        list.append(home.appendingPathComponent(".claude/projects"))
        list.append(home.appendingPathComponent(".config/claude/projects"))
        return list
    }

    /// Runs on the background queue.
    private func scan() -> (days: [Day], found: Bool) {
        let fm = FileManager.default
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        guard let windowStart = calendar.date(byAdding: .day, value: -6, to: startOfToday) else { return ([], false) }
        var found = false
        var seen = Set<String>()
        var all: [String: Entry] = [:]

        for folder in Self.folders where fm.fileExists(atPath: folder.path) {
            found = true
            guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in walker where url.pathExtension == "jsonl" {
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                guard let modified = values?.contentModificationDate, modified >= windowStart else { continue }
                let size = values?.fileSize ?? 0
                let path = url.path
                seen.insert(path)
                if let cached = files[path], cached.size == size {
                    all.merge(cached.entries) { first, _ in first }
                    continue
                }
                let entries = Self.parse(url, since: windowStart)
                files[path] = FileCache(size: size, entries: entries)
                all.merge(entries) { first, _ in first }
            }
        }
        files = files.filter { seen.contains($0.key) }

        var days: [Day] = (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset - 6, to: startOfToday).map { Day(date: $0) }
        }
        for entry in all.values {
            let day = calendar.startOfDay(for: entry.date)
            guard let index = days.firstIndex(where: { $0.date == day }) else { continue }
            days[index].replies += 1
            days[index].input += entry.input
            days[index].output += entry.output
            days[index].cacheWrite += entry.cacheWrite
            days[index].cacheRead += entry.cacheRead
        }
        return (days, found)
    }

    private static let isoFull: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let isoPlain = ISO8601DateFormatter()

    /// Each reply once (streamed replies are logged more than once), keyed by message and request id.
    private static func parse(_ url: URL, since start: Date) -> [String: Entry] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [:] }
        var entries: [String: Entry] = [:]
        for line in data.split(separator: 0x0A) {
            // Cheap check before decoding JSON.
            guard line.count > 40, line.range(of: Data("\"usage\"".utf8)) != nil,
                  let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let message = object["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any],
                  let stamp = object["timestamp"] as? String,
                  let date = isoFull.date(from: stamp) ?? isoPlain.date(from: stamp),
                  date >= start else { continue }
            let key = "\(message["id"] as? String ?? UUID().uuidString)|\(object["requestId"] as? String ?? "")"
            let number = { (name: String) -> Int in (usage[name] as? NSNumber)?.intValue ?? 0 }
            entries[key] = Entry(
                date: date,
                input: number("input_tokens"),
                output: number("output_tokens"),
                cacheWrite: number("cache_creation_input_tokens"),
                cacheRead: number("cache_read_input_tokens")
            )
        }
        return entries
    }

    /// 1234567 as "1.2M".
    static func short(_ value: Int) -> String {
        switch value {
        case 1_000_000_000...: return String(format: "%.1fB", Double(value) / 1_000_000_000)
        case 1_000_000...: return String(format: "%.1fM", Double(value) / 1_000_000)
        case 1_000...: return String(format: "%.0fK", Double(value) / 1_000)
        default: return "\(value)"
        }
    }
}

// MARK: Sample data for rendered screenshots

extension ClaudeUsage {
    func preview(_ sample: [Day], limits: Limits? = nil) {
        days = sample
        found = true
        self.limits = limits
    }
}
