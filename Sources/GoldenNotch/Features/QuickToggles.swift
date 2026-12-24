import AppKit
import Carbon.HIToolbox

/// One-shot system switches run from Search: dark mode, desktop icons, hidden files, the Trash,
/// lock, quit everything, clean a link, paste without formatting. Each acts on this Mac only.
enum QuickToggles {
    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    private static func background(_ work: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async(execute: work)
    }

    private static func note(_ text: String, _ symbol: String) {
        DispatchQueue.main.async { QuickTools.note(text, symbol: symbol) }
    }

    /// Asks before something that can't be taken back.
    private static func confirm(_ title: String, _ detail: String, button: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Appearance and Finder

    static func toggleDarkMode() {
        background {
            let result = run("/usr/bin/osascript", ["-e", "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"])
            note(result.status == 0 ? "Appearance switched" : "Allow GoldenNotch to control System Events first", "circle.lefthalf.filled")
        }
    }

    /// Flips a true/false Finder setting and restarts Finder so it takes effect. Returns the new value.
    private static func flipFinder(_ key: String, default fallback: Bool) -> Bool {
        let current = run("/usr/bin/defaults", ["read", "com.apple.finder", key]).output
        let now = current.isEmpty ? fallback : ["1", "true", "yes"].contains(current.lowercased())
        run("/usr/bin/defaults", ["write", "com.apple.finder", key, "-bool", now ? "false" : "true"])
        run("/usr/bin/killall", ["Finder"])
        return !now
    }

    static func toggleDesktopIcons() {
        background {
            let shown = flipFinder("CreateDesktop", default: true)
            note(shown ? "Desktop icons shown" : "Desktop icons hidden", "menubar.dock.rectangle")
        }
    }

    static func toggleHiddenFiles() {
        background {
            let shown = flipFinder("AppleShowAllFiles", default: false)
            note(shown ? "Hidden files shown" : "Hidden files hidden again", "eye")
        }
    }

    static func emptyTrash() {
        guard confirm("Empty the Trash?", "Everything in the Trash is deleted for good.", button: "Empty Trash") else { return }
        background {
            let result = run("/usr/bin/osascript", ["-e", "tell application \"Finder\" to empty trash"])
            note(result.status == 0 ? "Trash emptied" : "Couldn't empty the Trash", "trash")
        }
    }

    // MARK: Session

    /// Control-Command-Q, the system's own lock shortcut.
    static func lockScreen() {
        guard AXIsProcessTrusted() else {
            QuickTools.note("Locking needs Accessibility", symbol: "lock")
            return
        }
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_Q), keyDown: down)
            event?.flags = [.maskControl, .maskCommand]
            event?.post(tap: .cghidEventTap)
        }
    }

    /// The apps Quit All would close: ordinary apps with a Dock icon, never Finder or GoldenNotch.
    static func quittable(_ apps: [(bundleID: String?, regular: Bool, isSelf: Bool)]) -> [Int] {
        apps.indices.filter { apps[$0].regular && !apps[$0].isSelf && apps[$0].bundleID != "com.apple.finder" }
    }

    static func quitAllApps() {
        let running = NSWorkspace.shared.runningApplications
        let picks = quittable(running.map { ($0.bundleIdentifier, $0.activationPolicy == .regular, $0 == NSRunningApplication.current) }).map { running[$0] }
        guard !picks.isEmpty else { return }
        let names = picks.compactMap(\.localizedName).sorted().joined(separator: ", ")
        guard confirm("Quit \(picks.count) apps?", "\(names).\n\nApps with unsaved work will ask before closing.", button: "Quit All") else { return }
        picks.forEach { $0.terminate() }
    }

    // MARK: Clipboard

    static func cleanCopiedLink() {
        let pasteboard = NSPasteboard.general
        guard let text = pasteboard.string(forType: .string) else {
            QuickTools.note("No link on the clipboard", symbol: "link")
            return
        }
        guard let cleaned = LinkCleaner.clean(text) else {
            QuickTools.note("Nothing to clean", symbol: "link")
            return
        }
        pasteboard.clearContents()
        pasteboard.setString(cleaned, forType: .string)
        QuickTools.note("Link cleaned", symbol: "link")
    }

    /// Pastes what's on the clipboard as plain text into the app in front, then puts the original back.
    static func pastePlain() {
        let pasteboard = NSPasteboard.general
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else { return }
        guard AXIsProcessTrusted() else {
            QuickTools.note("Pasting needs Accessibility", symbol: "textformat")
            return
        }
        // Everything that was on the clipboard, to put back afterwards.
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        // Marked as a stand-in, so clipboard histories (this one too) don't count it as something you copied.
        let standIn = NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setString("", forType: standIn)
        let stamp = pasteboard.changeCount
        let restore = {
            // Only if nothing else was copied in the meantime.
            guard pasteboard.changeCount == stamp, !saved.isEmpty else { return }
            pasteboard.clearContents()
            pasteboard.writeObjects(saved.map { pairs in
                let item = NSPasteboardItem()
                pairs.forEach { item.setData($0.1, forType: $0.0) }
                item.setString("", forType: standIn)
                return item
            })
        }
        MainActor.assumeIsolated {
            ClipboardPaster.pressPaste { pasted in
                // The app reads the clipboard a moment after the keys arrive.
                DispatchQueue.main.asyncAfter(deadline: .now() + (pasted ? 0.6 : 0), execute: restore)
            }
        }
    }
}
