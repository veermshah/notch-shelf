import AppKit

/// A simple countdown timer that shows in the notch while it runs.
final class TimerService: ObservableObject {
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var isRunning = false
    @Published private(set) var isPaused = false

    /// A Pomodoro run: 25 minutes of focus, 5 minute breaks, and a 15 minute break after every fourth focus.
    struct Pomodoro: Equatable {
        enum Stage: Equatable { case focus, shortBreak, longBreak }
        var stage = Stage.focus
        /// Which focus block this is, counting from 1.
        var round = 1

        static let roundsPerSet = 4

        var minutes: Double {
            switch stage {
            case .focus: return 25
            case .shortBreak: return 5
            case .longBreak: return 15
            }
        }

        var title: String {
            switch stage {
            case .focus: return "Focus \((round - 1) % Self.roundsPerSet + 1) of \(Self.roundsPerSet)"
            case .shortBreak: return "Short break"
            case .longBreak: return "Long break"
            }
        }

        /// What comes after this stage.
        var next: Pomodoro {
            switch stage {
            case .focus: return Pomodoro(stage: round % Self.roundsPerSet == 0 ? .longBreak : .shortBreak, round: round)
            case .shortBreak, .longBreak: return Pomodoro(stage: .focus, round: round + 1)
            }
        }
    }

    @Published private(set) var pomodoro: Pomodoro?
    /// What to say when the countdown that just ended is announced.
    private(set) var finishedTitle = "Time's up"

    var onFinish: (() -> Void)?

    private var endDate: Date?
    private var ticker: Timer?

    var displayText: String { Self.format(remaining) }

    func startPomodoro() {
        begin(Pomodoro())
    }

    /// Ends the current focus block or break now and starts the next one.
    func skipStage() {
        guard let pomodoro else { return }
        begin(pomodoro.next)
    }

    private func begin(_ stage: Pomodoro) {
        start(minutes: stage.minutes)
        pomodoro = stage
    }

    func start(minutes: Double) {
        pomodoro = nil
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
        pomodoro = nil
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
            if let finished = pomodoro {
                // Straight on to the break, or back to work.
                let next = finished.next
                finishedTitle = next.stage == .focus ? "Break's over: \(next.title.lowercased())" : "\(next.title): \(Int(next.minutes)) minutes"
                begin(next)
            } else {
                finishedTitle = "Time's up"
            }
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
