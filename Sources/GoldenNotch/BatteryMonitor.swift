import Foundation
import IOKit
import IOKit.ps

/// Reads the internal battery through IOKit's power source API. Purely local.
final class BatteryMonitor: ObservableObject {
    struct State: Equatable {
        var hasBattery = false
        var percent = 0
        var isCharging = false
        var isPluggedIn = false
        var isCharged = false
        var minutesToEmpty: Int?
        var minutesToFull: Int?
        /// From the battery's own controller: charge cycles, health (today's capacity against new) and temperature.
        var cycleCount: Int?
        var healthPercent: Int?
        var temperatureCelsius: Double?
        /// Power going into (positive) or out of (negative) the battery right now, in watts.
        var watts: Double?

        /// A percent the battery is heading for, and about when it gets there.
        struct Milestone: Equatable {
            var percent: Int
            var minutes: Int

            func label(from now: Date = Date()) -> String {
                let time = now.addingTimeInterval(Double(minutes) * 60).formatted(date: .omitted, time: .shortened)
                return percent == 0 ? "Empty at \(time)" : "\(percent)% at \(time)"
            }
        }

        /// Charging slows down past 80% to protect the battery, so the last fifth takes far longer per percent.
        /// The weight is how long one percent takes at `percent`, against one percent below 80%.
        private static func chargeWeight(_ percent: Int) -> Double {
            percent < 80 ? 1 : 1 + Double(percent - 79) * 0.14
        }

        private static func chargeWeight(from start: Int, to end: Int) -> Double {
            guard end > start else { return 0 }
            return (start..<end).reduce(0) { $0 + chargeWeight($1) }
        }

        /// The next percents worth knowing about, soonest first. Estimates, scaled from macOS's own
        /// "time to full" or "time to empty", so they move when the Mac's workload does.
        var milestones: [Milestone] {
            guard hasBattery else { return [] }
            if isCharging, let toFull = minutesToFull, toFull > 0, percent < 100 {
                let whole = Self.chargeWeight(from: percent, to: 100)
                guard whole > 0 else { return [] }
                return [50, 80, 100].filter { $0 > percent }.map { target in
                    let share = Self.chargeWeight(from: percent, to: target) / whole
                    return Milestone(percent: target, minutes: max(1, Int((Double(toFull) * share).rounded())))
                }
            }
            if !isPluggedIn, let toEmpty = minutesToEmpty, toEmpty > 0, percent > 0 {
                // Draining is close to even, percent by percent.
                return [50, 20, 10, 0].filter { $0 < percent }.map { target in
                    let share = Double(percent - target) / Double(percent)
                    return Milestone(percent: target, minutes: max(1, Int((Double(toEmpty) * share).rounded())))
                }
            }
            return []
        }

        /// The two milestones that fit on the battery card: the next one, and full or empty.
        func milestoneLine(from now: Date = Date()) -> String? {
            let all = milestones
            guard let last = all.last else { return nil }
            var shown = [all[0]]
            if all.count > 1 { shown.append(last) }
            return shown.map { $0.label(from: now) }.joined(separator: " · ")
        }

        /// Everything, for the tooltip.
        func details(from now: Date = Date()) -> String {
            var lines = [summary]
            lines += milestones.map { $0.label(from: now) + " (in \(Self.format($0.minutes)))" }
            if let watts, abs(watts) >= 0.5 {
                lines.append(watts > 0 ? String(format: "Charging at %.0f W", watts) : String(format: "Using %.1f W", -watts))
            }
            if let healthPercent { lines.append("Health \(healthPercent)%") }
            if let cycleCount { lines.append("\(cycleCount) cycles") }
            if let temperatureCelsius { lines.append(String(format: "%.0f°C", temperatureCelsius)) }
            if !milestones.isEmpty { lines.append("Times are estimates and change with what the Mac is doing.") }
            return lines.joined(separator: "\n")
        }

        var summary: String {
            if isPluggedIn && !isCharging && (isCharged || percent >= 100) { return "Fully charged" }
            if isCharging {
                if let minutes = minutesToFull, minutes > 0 { return "Full in \(Self.format(minutes))" }
                return "Charging"
            }
            if isPluggedIn { return "Plugged in, not charging" }
            if let minutes = minutesToEmpty, minutes > 0 { return "\(Self.format(minutes)) left" }
            return "Estimating time left"
        }

        static func format(_ minutes: Int) -> String {
            let hours = minutes / 60
            let mins = minutes % 60
            if hours > 0 { return "\(hours)h \(String(format: "%02d", mins))m" }
            return "\(mins)m"
        }
    }

    @Published private(set) var state = State()

    private var runLoopSource: CFRunLoopSource?
    private var timer: Timer?

    func start() {
        refresh()

        // IOKit calls us whenever the power source changes (plugging in, percent changes, and so on).
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.refresh()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        }

        // Backup refresh, since the time estimate can change without a notification.
        let refreshTimer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(refreshTimer, forMode: .common)
        timer = refreshTimer
    }

    func refresh() {
        let newState = Self.readState()
        if Thread.isMainThread {
            if newState != state { state = newState }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, newState != self.state else { return }
                self.state = newState
            }
        }
    }

    /// Reads the AppleSmartBattery entry in the I/O Registry. Read only; changes nothing.
    private static func readHealth(into state: inout State) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = properties?.takeRetainedValue() as? [String: Any] else { return }
        state.cycleCount = dictionary["CycleCount"] as? Int
        let design = dictionary["DesignCapacity"] as? Int ?? 0
        let maximum = (dictionary["AppleRawMaxCapacity"] as? Int) ?? (dictionary["NominalChargeCapacity"] as? Int) ?? 0
        if design > 0, maximum > 0 {
            state.healthPercent = min(Int((Double(maximum) / Double(design) * 100).rounded()), 100)
        }
        // Amperage is signed milliamps (negative while draining), Voltage is millivolts.
        if let amperage = (dictionary["Amperage"] as? NSNumber)?.int64Value,
           let voltage = (dictionary["Voltage"] as? NSNumber)?.int64Value, voltage > 0,
           abs(amperage) < 20_000 {
            // Rounded so small flickers don't republish the state every minute.
            state.watts = (Double(amperage) * Double(voltage) / 1_000_000 * 2).rounded() / 2
        }
        if let temperature = dictionary["Temperature"] as? Int, temperature > 0 {
            state.temperatureCelsius = Double(temperature) / 100
        }
    }

    private static func readState() -> State {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return State()
        }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            guard (description["Type"] as? String) == "InternalBattery" else { continue }

            let current = description["Current Capacity"] as? Int ?? 0
            let maximum = description["Max Capacity"] as? Int ?? 100
            let percent = maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : current

            var state = State()
            state.hasBattery = true
            state.percent = min(max(percent, 0), 100)
            state.isCharging = description["Is Charging"] as? Bool ?? false
            state.isPluggedIn = (description["Power Source State"] as? String) == "AC Power"
            state.isCharged = description["Is Charged"] as? Bool ?? false

            if let toEmpty = description["Time to Empty"] as? Int, toEmpty > 0 {
                state.minutesToEmpty = toEmpty
            } else if !state.isPluggedIn {
                // Fall back to the system-wide estimate (seconds; negative means unknown or unlimited).
                let estimate = IOPSGetTimeRemainingEstimate()
                if estimate > 0 { state.minutesToEmpty = Int(estimate / 60) }
            }
            if let toFull = description["Time to Full Charge"] as? Int, toFull > 0 {
                state.minutesToFull = toFull
            }
            readHealth(into: &state)
            return state
        }
        return State()
    }
}

// MARK: Sample data for rendered screenshots

extension BatteryMonitor {
    func preview(_ sample: State) { state = sample }
}
