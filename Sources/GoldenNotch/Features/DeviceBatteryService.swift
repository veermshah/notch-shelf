import Foundation

/// Battery levels of connected Bluetooth devices (AirPods left, right and case; Magic Mouse, Keyboard, Trackpad),
/// read from macOS's own Bluetooth report. Needs no permission. Devices that don't report a level get no number.
@MainActor
final class DeviceBatteryService: ObservableObject {
    struct Battery: Equatable {
        var main: Int?
        var left: Int?
        var right: Int?
        var caseLevel: Int?

        var isEmpty: Bool { main == nil && left == nil && right == nil && caseLevel == nil }

        /// Short text for the notch wing, like "L 85 R 90" or "62%".
        var short: String? {
            if left != nil || right != nil {
                return [left.map { "L \($0)" }, right.map { "R \($0)" }].compactMap { $0 }.joined(separator: " ")
            }
            return main.map { "\($0)%" }
        }

        /// The full line for lists: "Left 85%, Right 90%, Case 70%".
        var long: String? {
            let parts = [
                main.map { "\($0)%" },
                left.map { "Left \($0)%" },
                right.map { "Right \($0)%" },
                caseLevel.map { "Case \($0)%" },
            ].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }

        /// "L 85 · R 90 · Case 70%" for the banner under the notch.
        var compact: String? {
            let parts = [
                main.map { "\($0)%" },
                left.map { "L \($0)" },
                right.map { "R \($0)" },
                caseLevel.map { "Case \($0)%" },
            ].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }

        /// The lowest earbud or device level (the case doesn't count for low battery alerts).
        var lowest: Int? { [main, left, right].compactMap { $0 }.min() }
    }

    /// Battery levels by device name.
    @Published private(set) var levels: [String: Battery] = [:]

    /// A device dropped to the low battery level (once per charge).
    var onLow: ((_ name: String, _ level: Int) -> Void)?

    private var warned = Set<String>()
    private var timer: Timer?
    private var isReading = false

    /// Re-reads levels; reading takes a moment, so it runs off the main thread.
    func refresh(then completion: (() -> Void)? = nil) {
        guard Prefs.deviceBatteries, !isReading else {
            completion?()
            return
        }
        isReading = true
        DispatchQueue.global(qos: .utility).async {
            let result = Self.read()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isReading = false
                if result != self.levels { self.levels = result }
                self.checkLow()
                completion?()
            }
        }
    }

    /// Checks again every 15 minutes, only while a device is connected (for the low battery alert).
    func update(connectedCount: Int) {
        if Prefs.deviceBatteries, connectedCount > 0 {
            guard timer == nil else { return }
            let check = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            check.tolerance = 60
            RunLoop.main.add(check, forMode: .common)
            timer = check
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    func battery(for name: String) -> Battery? {
        levels[name]
    }

    private func checkLow() {
        let threshold = Int(Prefs.lowDeviceBattery)
        for (name, battery) in levels {
            guard let lowest = battery.lowest else { continue }
            if lowest <= threshold {
                if !warned.contains(name) {
                    warned.insert(name)
                    onLow?(name, lowest)
                }
            } else if lowest > threshold + 10 {
                // Charged back up: warn again next time it runs low.
                warned.remove(name)
            }
        }
    }

    // MARK: Reading

    nonisolated private static func read() -> [String: Battery] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(data)
    }

    nonisolated static func parse(_ data: Data) -> [String: Battery] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [:] }
        var result: [String: Battery] = [:]
        for section in sections {
            guard let connected = section["device_connected"] as? [[String: Any]] else { continue }
            for entry in connected {
                for (name, value) in entry {
                    guard let info = value as? [String: Any] else { continue }
                    let battery = Battery(
                        main: percent(info["device_batteryLevelMain"] ?? info["device_batteryLevel"]),
                        left: percent(info["device_batteryLevelLeft"]),
                        right: percent(info["device_batteryLevelRight"]),
                        caseLevel: percent(info["device_batteryLevelCase"])
                    )
                    if !battery.isEmpty { result[name] = battery }
                }
            }
        }
        return result
    }

    nonisolated private static func percent(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        guard let text = value as? String else { return nil }
        return Int(text.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
    }

    // MARK: Sample data for rendered screenshots

    func preview(_ sample: [String: Battery]) { levels = sample }
}
