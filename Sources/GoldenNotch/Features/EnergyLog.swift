import AppKit
import Darwin
import IOKit.ps

/// Keeps a record of what GoldenNotch itself costs to run: processor time, how often it wakes the
/// processor, the energy macOS bills it for, and memory, each with what the notch was showing.
/// One reading a minute; a summary line every ten minutes, and a warning straight away when a
/// minute is expensive, so the log says which feature was on screen at the time.
@MainActor
final class EnergyLog {
    static let shared = EnergyLog()

    /// What the app is doing right now, in a few words ("closed, showing music").
    var context: (() -> String)?

    struct Reading: Equatable {
        var cpuSeconds: Double
        var wakeups: UInt64
        var energyJoules: Double
        var memoryMB: Double
    }

    /// The cost of the time between two readings.
    struct Cost: Equatable {
        var seconds: Double
        var cpuPercent: Double
        var wakeupsPerSecond: Double
        var milliwatts: Double
        var memoryMB: Double

        /// Worth a warning: more than a few percent of a core, or waking the processor constantly.
        var isHeavy: Bool { cpuPercent >= EnergyLog.heavyCPU || wakeupsPerSecond >= EnergyLog.heavyWakeups }

        var line: String {
            String(format: "%.1f%% of a core, %.0f wakeups a second, %.0f mW, %.0f MB", cpuPercent, wakeupsPerSecond, milliwatts, memoryMB)
        }
    }

    nonisolated static let heavyCPU = 4.0
    nonisolated static let heavyWakeups = 150.0

    static func cost(from old: Reading, to new: Reading, seconds: Double) -> Cost? {
        guard seconds > 0, new.cpuSeconds >= old.cpuSeconds, new.wakeups >= old.wakeups else { return nil }
        return Cost(
            seconds: seconds,
            cpuPercent: (new.cpuSeconds - old.cpuSeconds) / seconds * 100,
            wakeupsPerSecond: Double(new.wakeups - old.wakeups) / seconds,
            milliwatts: max(0, new.energyJoules - old.energyJoules) / seconds * 1000,
            memoryMB: new.memoryMB
        )
    }

    private var timer: Timer?
    private var last: (reading: Reading, at: Date)?
    private var windowStart: (reading: Reading, at: Date)?
    private var lastWarning = Date.distantPast
    private var minutes = 0

    func start() {
        guard timer == nil, !SnapshotMode.isActive else { return }
        if let now = Self.read() {
            last = (now, Date())
            windowStart = last
        }
        let tick = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        tick.tolerance = 10
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    private func sample() {
        guard let now = Self.read() else { return }
        let date = Date()
        let power = Self.onBattery ? "on battery" : "plugged in"
        let doing = context?() ?? "unknown"
        if let last, let minute = Self.cost(from: last.reading, to: now, seconds: date.timeIntervalSince(last.at)),
           minute.isHeavy, date.timeIntervalSince(lastWarning) > 240 {
            lastWarning = date
            Log.warn("energy", "Busy minute: \(minute.line). \(doing), \(power)")
        }
        last = (now, date)
        minutes += 1
        if minutes % 10 == 0, let start = windowStart,
           let window = Self.cost(from: start.reading, to: now, seconds: date.timeIntervalSince(start.at)) {
            Log.info("energy", "Last 10 minutes: \(window.line). \(doing), \(power)")
            windowStart = (now, date)
        }
    }

    /// The process's running totals, from the same counters Activity Monitor reads.
    static func read() -> Reading? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }
        // Processor time is counted in the machine's own time units; convert to seconds.
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let nanos = Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(max(base.denom, 1))
        return Reading(
            cpuSeconds: nanos / 1_000_000_000,
            wakeups: info.ri_pkg_idle_wkups + info.ri_interrupt_wkups,
            energyJoules: Double(info.ri_billed_energy) / 1_000_000_000,
            memoryMB: Double(info.ri_phys_footprint) / 1_048_576
        )
    }

    static var onBattery: Bool {
        // Low Power Mode or no charger: either way, worth knowing when reading the numbers.
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? else { return false }
        return source == kIOPMBatteryPowerKey
    }
}
