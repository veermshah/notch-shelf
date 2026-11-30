import Foundation

/// How much you've used Claude Code today and over the last 7 days, read from the logs Claude Code keeps
/// on this Mac (~/.claude/projects). Read only; nothing is sent anywhere. Your plan's limits (the
/// percentages Claude Code shows in /usage) aren't in those logs, so this counts replies and tokens.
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
        queue.async { [weak self] in
            guard let self else { return }
            let result = self.scan()
            DispatchQueue.main.async {
                if self.days != result.days { self.days = result.days }
                if self.found != result.found { self.found = result.found }
            }
        }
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
    func preview(_ sample: [Day]) {
        days = sample
        found = true
    }
}
