import AppKit
import Vision

extension Notification.Name {
    /// A short note for the closed notch: userInfo "text" and "symbol".
    static let notchNote = Notification.Name("GoldenNotchNote")
}

/// Small tools run from Search: pick a color, copy text from the screen, mirror or extend displays,
/// free a port. Each works on this Mac only.
enum QuickTools {
    /// A small note beside the notch; `detail` drops a line down below it and stays a little longer.
    static func note(_ text: String, symbol: String, detail: String? = nil) {
        var info = ["text": text, "symbol": symbol]
        info["detail"] = detail
        NotificationCenter.default.post(name: .notchNote, object: nil, userInfo: info)
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Color

    private static var sampler: NSColorSampler?

    /// The system eyedropper; the color you click is copied as #RRGGBB.
    static func pickColor() {
        let picker = NSColorSampler()
        sampler = picker
        picker.show { color in
            sampler = nil
            guard let rgb = color?.usingColorSpace(.sRGB) else { return }
            let hex = hex(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
            copy(hex)
            note("Copied \(hex)", symbol: "eyedropper")
        }
    }

    static func hex(red: CGFloat, green: CGFloat, blue: CGFloat) -> String {
        func part(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(red), part(green), part(blue))
    }

    // MARK: Text from the screen

    /// Drag over anything on screen; the text in it is copied. The picture is read on this Mac and deleted.
    static func copyTextFromScreen() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("goldennotch-text-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", file.path]
        process.terminationHandler = { _ in
            defer { try? FileManager.default.removeItem(at: file) }
            // Pressing Escape leaves no file.
            guard let image = Redactor.load(file) else { return }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            DispatchQueue.main.async {
                guard !lines.isEmpty else { note("No text found", symbol: "text.viewfinder"); return }
                copy(lines.joined(separator: "\n"))
                note(lines.count == 1 ? "Copied 1 line" : "Copied \(lines.count) lines", symbol: "text.viewfinder")
            }
        }
        do { try process.run() } catch { Log.error("tools", "Couldn't start the screen selection: \(error.localizedDescription)") }
    }

    // MARK: Displays

    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static var hasSecondDisplay: Bool { onlineDisplays().count > 1 }
    static var isMirroring: Bool { onlineDisplays().contains { CGDisplayIsInMirrorSet($0) != 0 } }

    /// Mirror every other display to the main one, or go back to separate displays.
    /// Lasts until you log out or change it in System Settings, Displays.
    @discardableResult
    static func setMirroring(_ on: Bool) -> Bool {
        let displays = onlineDisplays()
        let main = CGMainDisplayID()
        guard displays.count > 1 else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        for display in displays where display != main {
            CGConfigureDisplayMirrorOfDisplay(config, display, on ? main : kCGNullDirectDisplay)
        }
        let ok = CGCompleteDisplayConfiguration(config, .forSession) == .success
        Log.info("displays", "\(on ? "Mirror" : "Extend") displays: \(ok ? "done" : "failed")")
        note(ok ? (on ? "Mirroring" : "Extended") : "Couldn't change displays", symbol: on ? "rectangle.on.rectangle" : "rectangle.split.2x1")
        return ok
    }

    // MARK: Ports

    struct Listener: Equatable {
        let pid: Int32
        let name: String
    }

    /// "port 3000" or ":3000".
    static func portQuery(_ text: String) -> Int? {
        let lower = text.lowercased().trimmingCharacters(in: .whitespaces)
        let digits: Substring
        if lower.hasPrefix("port ") { digits = lower.dropFirst(5) } else if lower.hasPrefix(":") { digits = lower.dropFirst(1) } else { return nil }
        let trimmed = digits.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 5, trimmed.allSatisfy(\.isNumber), let port = Int(trimmed), (1...65_535).contains(port) else { return nil }
        return port
    }

    /// Your own process listening on a TCP port, if any.
    static func listener(on port: Int) -> Listener? {
        guard (1...65_535).contains(port) else { return nil }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-b", "-w", "-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fpc"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        var pid: Int32?
        var name = ""
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            if line.hasPrefix("p"), pid == nil { pid = Int32(line.dropFirst()) } else if line.hasPrefix("c"), name.isEmpty { name = String(line.dropFirst()) }
        }
        guard let pid, pid > 1, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        return Listener(pid: pid, name: name.isEmpty ? "process \(pid)" : name)
    }

    /// Asks whatever is listening on the port to quit (looked up again now, so it can't hit a reused id).
    static func freePort(_ port: Int) {
        guard let found = listener(on: port) else { note("Port \(port) is free", symbol: "network"); return }
        let ok = kill(found.pid, SIGTERM) == 0
        note(ok ? "Stopped \(found.name)" : "Couldn't stop \(found.name)", symbol: "network")
    }
}
