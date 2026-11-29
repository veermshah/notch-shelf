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
