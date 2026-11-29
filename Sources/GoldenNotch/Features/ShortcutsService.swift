import Foundation

/// Runs your Shortcuts from the notch through the `shortcuts` command that ships with macOS.
final class ShortcutsService: ObservableObject {
    @Published private(set) var names: [String] = []
    @Published private(set) var running: String?
    @Published private(set) var lastResult: String?

    private let queue = DispatchQueue(label: "brimstash.shortcuts")
    private var loaded = false

    func loadIfNeeded() {
        guard !loaded, !SnapshotMode.isActive else { return }
        refresh()
    }

    func refresh() {
        loaded = true
        queue.async { [weak self] in
            let output = Self.run(["list"]).output
            let names = output
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            DispatchQueue.main.async { self?.names = names }
        }
    }

    func run(_ name: String) {
        guard running == nil else { return }
        running = name
        lastResult = nil
        queue.async { [weak self] in
            let result = Self.run(["run", name])
            DispatchQueue.main.async {
                self?.running = nil
                self?.lastResult = result.status == 0 ? "Ran \(name)" : "Couldn't run \(name)"
            }
        }
    }

    private static func run(_ arguments: [String]) -> (output: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return ("", -1)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(data: data, encoding: .utf8) ?? "", process.terminationStatus)
    }
}

// MARK: Sample data for rendered screenshots

extension ShortcutsService {
    func preview(_ sample: [String]) { names = sample }
}
