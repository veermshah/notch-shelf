import AppKit

/// A simple countdown timer that shows in the notch while it runs.
final class TimerService: ObservableObject {
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var isRunning = false
    @Published private(set) var isPaused = false

    var onFinish: (() -> Void)?

    private var endDate: Date?
    private var ticker: Timer?

    var displayText: String { Self.format(remaining) }

    func start(minutes: Double) {
        total = minutes * 60
        remaining = total
        endDate = Date().addingTimeInterval(total)
        isPaused = false
        isRunning = true
        startTicker()
    }

    func addMinute() {
        guard isRunning else { return }
        total += 60
        if isPaused {
            remaining += 60
        } else {
            endDate = endDate?.addingTimeInterval(60)
            tick()
        }
    }

    func togglePause() {
        guard isRunning else { return }
        if isPaused {
            endDate = Date().addingTimeInterval(remaining)
            isPaused = false
        } else {
            tick()
            isPaused = true
        }
    }

    func cancel() {
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        isRunning = false
        isPaused = false
        remaining = 0
    }

    private func startTicker() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        guard isRunning, !isPaused, let endDate else { return }
        let left = endDate.timeIntervalSinceNow
        if left <= 0 {
            ticker?.invalidate()
            ticker = nil
            remaining = 0
            isRunning = false
            NSSound(named: "Glass")?.play()
            onFinish?()
        } else if Int(left.rounded(.up)) != Int(remaining.rounded(.up)) {
            remaining = left
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%d:%02d", minutes, secs)
    }
}

// MARK: Sample data for rendered screenshots

extension TimerService {
    func preview(total length: TimeInterval, remaining left: TimeInterval) {
        total = length
        remaining = left
        isRunning = true
        isPaused = false
    }
}
