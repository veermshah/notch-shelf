import AppKit
import Darwin

/// Which apps are holding the most memory, so the heavy ones can be quit.
///
/// There is no honest "clean memory" button on a Mac: macOS already reuses idle memory by itself, and
/// tools that claim to free it only force the system to throw away caches it then rebuilds. What does
/// free memory is quitting an app that holds a lot of it, so that is what this offers.
enum MemoryUsage {
    struct AppUse: Identifiable, Equatable {
        let id: pid_t
        let name: String
        /// Memory held by the app and its helper processes (approximate: shared memory is counted in each).
        let bytes: UInt64
    }

    struct Process: Equatable {
        let pid: pid_t
        let bytes: UInt64
        let path: String
    }

    struct Candidate: Equatable {
        let pid: pid_t
        let name: String
        let bundlePath: String
    }

    enum Pressure: Int {
        case normal = 1, warning = 2, critical = 4
        var word: String {
            switch self {
            case .normal: return "Healthy"
            case .warning: return "Tight"
            case .critical: return "Very tight"
            }
        }

        /// What the level means for you, in one line.
        var meaning: String {
            switch self {
            case .normal: return "Your Mac is coping fine, even if most memory looks used"
            case .warning: return "macOS is squeezing memory to keep up; closing an app will help"
            case .critical: return "Your Mac is leaning on the disk and slowing down; quit something"
            }
        }
    }

    /// Lines of `ps -axo pid=,rss=,comm=`: process id, resident kilobytes, executable path.
    static func parse(_ output: String) -> [Process] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = pid_t(parts[0]), let kilobytes = UInt64(parts[1]) else { return nil }
            return Process(pid: pid, bytes: kilobytes * 1024, path: String(parts[2]))
        }
    }

    /// Adds each app's helpers (anything running from inside its bundle) to the app itself.
    static func group(_ processes: [Process], apps: [Candidate]) -> [AppUse] {
        apps.compactMap { app -> AppUse? in
            let prefix = app.bundlePath.hasSuffix("/") ? app.bundlePath : app.bundlePath + "/"
            let total = processes.reduce(UInt64(0)) { sum, process in
                process.pid == app.pid || process.path.hasPrefix(prefix) ? sum + process.bytes : sum
            }
            return total > 0 ? AppUse(id: app.pid, name: app.name, bytes: total) : nil
        }
        .sorted { $0.bytes > $1.bytes }
    }

    /// The apps you could quit, heaviest first. Finder and GoldenNotch itself are left out.
    static func topApps(limit: Int, completion: @escaping ([AppUse]) -> Void) {
        let own = ProcessInfo.processInfo.processIdentifier
        let candidates = NSWorkspace.shared.runningApplications.compactMap { app -> Candidate? in
            guard app.activationPolicy == .regular, app.processIdentifier != own,
                  app.bundleIdentifier != "com.apple.finder", let path = app.bundleURL?.path else { return nil }
            return Candidate(pid: app.processIdentifier, name: app.localizedName ?? "App", bundlePath: path)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Foundation.Process()
            task.executableURL = URL(fileURLWithPath: "/bin/ps")
            task.arguments = ["-axo", "pid=,rss=,comm="]
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            var result: [AppUse] = []
            if (try? task.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                result = Array(group(parse(String(decoding: data, as: UTF8.self)), apps: candidates).prefix(limit))
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    static var swapUsed: UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? usage.xsu_used : 0
    }

    static var pressure: Pressure {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        return Pressure(rawValue: Int(level)) ?? .normal
    }

    /// Asks the app to quit the normal way, so it can still offer to save your work.
    static func quit(_ app: AppUse) {
        let asked = NSRunningApplication(processIdentifier: app.id)?.terminate() ?? false
        Log.info("memory", "Asked \(app.name) to quit (\(SystemStats.gigabytes(app.bytes))): \(asked ? "sent" : "not running")")
    }
}
