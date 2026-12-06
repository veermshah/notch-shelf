import Foundation

/// How much you've used OpenAI's Codex over the last 7 days and how full your plan's limits are,
/// read from the session logs Codex keeps on this Mac (~/.codex/sessions). Nothing is sent anywhere
/// and no sign-in is read: Codex writes its token counts and limit percentages into those logs itself.
/// The limits are as fresh as the last time Codex ran.
final class CodexUsage: ObservableObject {
    static let shared = CodexUsage()

    struct Day: Identifiable, Equatable {
        let date: Date
        var replies = 0
        var tokens = 0
        var id: Date { date }
    }

    /// One of the plan's limits: how much is used (0 to 1), over what window, and when it resets.
    struct Limit: Equatable {
        var used: Double
        var windowMinutes: Int
        var resets: Date?

        /// "5-hour", "Week", "3-day".
        var label: String {
            switch windowMinutes {
            case 10080: return "Week"
            case ..<1440: return "\(max(1, Int((Double(windowMinutes) / 60).rounded())))-hour"
            default: return "\(Int((Double(windowMinutes) / 1440).rounded()))-day"
            }
        }
    }

    struct Limits: Equatable {
        var list: [Limit]
        var plan: String?
        var asOf: Date
    }

    /// One "token_count" line from a session log.
    struct Event: Equatable {
        var date: Date
        /// Running totals for the session, or nil when the line only carries limits.
        var total: Int?
        var limits: Limits?
    }

    /// The last 7 days, oldest first; the last one is today.
    @Published private(set) var days: [Day] = []
    @Published private(set) var limits: Limits?
    @Published private(set) var found = false

    private let queue = DispatchQueue(label: "goldennotch.codex-usage", qos: .utility)
    private var cache: [String: (size: Int, events: [Event])] = [:]
    private var lastScan = Date.distantPast

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions", isDirectory: true)
    }

    /// Reads the logs again, at most once every `minInterval` seconds. Only called while the Usage
    /// section is open, so Codex costs nothing the rest of the time.
    func refresh(minInterval: TimeInterval = 30) {
        guard !SnapshotMode.isActive, Date().timeIntervalSince(lastScan) >= minInterval else { return }
        lastScan = Date()
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.scan(now: Date())
            DispatchQueue.main.async {
                if self.days != result.days { self.days = result.days }
                if self.limits != result.limits { self.limits = result.limits }
                if self.found != result.found { self.found = result.found }
            }
        }
    }

    private func scan(now: Date) -> (days: [Day], limits: Limits?, found: Bool) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: Self.folder.path) else { return ([], nil, false) }
        let cutoff = now.addingTimeInterval(-8 * 86400)
        var sessions: [[Event]] = []
        var seen: Set<String> = []
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        if let walker = manager.enumerator(at: Self.folder, includingPropertiesForKeys: keys) {
            for case let url as URL in walker where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                      let changed = values.contentModificationDate, changed >= cutoff else { continue }
                let size = values.fileSize ?? 0
                seen.insert(url.path)
                if let cached = cache[url.path], cached.size == size {
                    sessions.append(cached.events)
                    continue
                }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let events = Self.events(in: text)
                cache[url.path] = (size, events)
                sessions.append(events)
            }
        }
        cache = cache.filter { seen.contains($0.key) }
        let summary = Self.summarize(sessions, now: now)
        return (summary.days, summary.limits, true)
    }

    private static let stamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// The token counts and limits in one session log.
    static func events(in text: String) -> [Event] {
        var events: [Event] = []
        text.enumerateLines { line, _ in
            // Most lines are messages; only parse the few that carry counts.
            guard line.contains("\"token_count\""), let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let payload = object["payload"] as? [String: Any], payload["type"] as? String == "token_count",
                  let time = object["timestamp"] as? String,
                  let date = stamp.date(from: time) ?? ISO8601DateFormatter().date(from: time) else { return }
            var total: Int?
            if let info = payload["info"] as? [String: Any], let usage = info["total_token_usage"] as? [String: Any] {
                let input = usage["input_tokens"] as? Int ?? 0
                let cached = usage["cached_input_tokens"] as? Int ?? 0
                let output = usage["output_tokens"] as? Int ?? 0
                // Like the Claude numbers: what was read and written, not counting cheap cache reads.
                total = max(0, input - cached) + output
            }
            var limits: Limits?
            if let rates = payload["rate_limits"] as? [String: Any] {
                let list = ["primary", "secondary"].compactMap { key -> Limit? in
                    guard let window = rates[key] as? [String: Any], let used = window["used_percent"] as? Double else { return nil }
                    var resets: Date?
                    if let at = window["resets_at"] as? Double { resets = Date(timeIntervalSince1970: at) }
                    else if let seconds = window["resets_in_seconds"] as? Double { resets = date.addingTimeInterval(seconds) }
                    return Limit(used: min(max(used / 100, 0), 1), windowMinutes: window["window_minutes"] as? Int ?? 0, resets: resets)
                }
                if !list.isEmpty {
                    // Shortest window first, like Claude's session then week.
                    limits = Limits(list: list.sorted { $0.windowMinutes < $1.windowMinutes }, plan: rates["plan_type"] as? String, asOf: date)
                }
            }
            if total != nil || limits != nil { events.append(Event(date: date, total: total, limits: limits)) }
        }
        return events
    }

    /// Seven days of totals from each session's running counts, and the newest limits.
    static func summarize(_ sessions: [[Event]], now: Date, calendar: Calendar = .current) -> (days: [Day], limits: Limits?) {
        let today = calendar.startOfDay(for: now)
        var days: [Day] = (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset - 6, to: today).map { Day(date: $0) }
        }
        var newest: Limits?
        for events in sessions {
            var before = 0
            for event in events.sorted(by: { $0.date < $1.date }) {
                if let limits = event.limits, limits.asOf >= (newest?.asOf ?? .distantPast) { newest = limits }
                guard let total = event.total else { continue }
                let added = total - before
                // A total that drops means the session was compacted or restarted: count from there.
                before = total
                guard added > 0, let index = days.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: event.date) }) else { continue }
                days[index].tokens += added
                days[index].replies += 1
            }
        }
        // A limit whose reset time has passed is empty again.
        if var limits = newest {
            limits.list = limits.list.map { limit in
                var limit = limit
                if let resets = limit.resets, resets <= now { limit.used = 0; limit.resets = nil }
                return limit
            }
            newest = limits
        }
        return (days, newest)
    }
}

// MARK: Sample data for rendered screenshots

extension CodexUsage {
    func preview(_ sample: [Day], limits: Limits?) {
        days = sample
        self.limits = limits
        found = true
    }
}
