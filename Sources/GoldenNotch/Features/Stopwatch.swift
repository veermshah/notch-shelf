import Foundation

/// A stopwatch with laps. It works out the time from when it started, so it never drifts and
/// does nothing in between; the closed notch only needs a nudge once a second.
final class Stopwatch: ObservableObject {
    static let shared = Stopwatch()

    @Published private(set) var isRunning = false
    @Published private(set) var laps: [TimeInterval] = []
    /// Whole seconds so far, for the closed notch.
    @Published private(set) var seconds = 0

    private var startedAt: Date?
    private var before: TimeInterval = 0
    private var ticker: Timer?

    /// Started at some point and not reset since.
    var isActive: Bool { isRunning || before > 0 }

    func elapsed(at now: Date = Date()) -> TimeInterval {
        before + (startedAt.map { max(now.timeIntervalSince($0), 0) } ?? 0)
    }

    func toggle(at now: Date = Date()) {
        if isRunning {
            before = elapsed(at: now)
            startedAt = nil
            isRunning = false
            ticker?.invalidate()
            ticker = nil
        } else {
            startedAt = now
            isRunning = true
            startTicker()
        }
        seconds = Int(elapsed(at: now))
    }

    /// Notes the time since the last lap.
    func lap(at now: Date = Date()) {
        guard isRunning else { return }
        laps.append(elapsed(at: now) - laps.reduce(0, +))
    }

    /// The lap being run now.
    func currentLap(at now: Date = Date()) -> TimeInterval { elapsed(at: now) - laps.reduce(0, +) }

    func reset() {
        ticker?.invalidate()
        ticker = nil
        startedAt = nil
        before = 0
        isRunning = false
        laps = []
        seconds = 0
    }

    private func startTicker() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = Int(self.elapsed())
            if now != self.seconds { self.seconds = now }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// "1:07.42", or "1:02:07" once it has run for an hour.
    static func format(_ time: TimeInterval) -> String {
        let hundredths = Int((time * 100).rounded(.down))
        let total = hundredths / 100
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60) }
        return String(format: "%d:%02d.%02d", total / 60, total % 60, hundredths % 100)
    }
}

/// A city's time, compared with yours.
enum WorldClock {
    /// Cities to pick from, by the name macOS uses for their time zone.
    static let choices = [
        "Pacific/Honolulu", "America/Anchorage", "America/Los_Angeles", "America/Denver", "America/Chicago", "America/New_York",
        "America/Toronto", "America/Mexico_City", "America/Bogota", "America/Sao_Paulo", "America/Argentina/Buenos_Aires",
        "Atlantic/Reykjavik", "Europe/London", "Europe/Lisbon", "Europe/Paris", "Europe/Madrid", "Europe/Berlin", "Europe/Rome",
        "Europe/Stockholm", "Europe/Athens", "Europe/Istanbul", "Europe/Moscow", "Africa/Cairo", "Africa/Lagos", "Africa/Nairobi",
        "Africa/Johannesburg", "Asia/Dubai", "Asia/Karachi", "Asia/Kolkata", "Asia/Dhaka", "Asia/Bangkok", "Asia/Jakarta",
        "Asia/Singapore", "Asia/Hong_Kong", "Asia/Shanghai", "Asia/Taipei", "Asia/Seoul", "Asia/Tokyo", "Australia/Perth",
        "Australia/Sydney", "Pacific/Auckland",
    ]
    static let limit = 4

    /// "Asia/Kolkata" is "Kolkata"; "America/New_York" is "New York".
    static func city(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }

    /// "5 hours ahead", "3.5 hours behind", "Same time", with "tomorrow" or "yesterday" when the date differs.
    static func difference(_ zone: TimeZone, from home: TimeZone = .current, at date: Date = Date()) -> String {
        let minutes = (zone.secondsFromGMT(for: date) - home.secondsFromGMT(for: date)) / 60
        var parts: [String] = []
        if minutes == 0 {
            parts.append("Same time")
        } else {
            let hours = Double(abs(minutes)) / 60
            let number = hours == hours.rounded() ? "\(Int(hours))" : "\((hours * 100).rounded() / 100)"
            parts.append("\(number) \(hours == 1 ? "hour" : "hours") \(minutes > 0 ? "ahead" : "behind")")
        }
        var there = Calendar(identifier: .gregorian)
        there.timeZone = zone
        var here = Calendar(identifier: .gregorian)
        here.timeZone = home
        let a = there.dateComponents([.year, .month, .day], from: date)
        let b = here.dateComponents([.year, .month, .day], from: date)
        if a != b { parts.append(minutes > 0 ? "tomorrow" : "yesterday") }
        return parts.joined(separator: ", ")
    }

    static func time(_ zone: TimeZone, at date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        formatter.timeZone = zone
        return formatter.string(from: date)
    }

    /// Whether the sun is roughly up there, for the little sun or moon.
    static func isDay(_ zone: TimeZone, at date: Date = Date()) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return (7..<19).contains(calendar.component(.hour, from: date))
    }
}
