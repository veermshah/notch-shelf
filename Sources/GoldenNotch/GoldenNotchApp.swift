import AppKit

@main
enum GoldenNotchMain {
    @MainActor
    static func main() {
        // Claude Code hook helper: forward one hook to the running app and exit, without starting the app.
        if let flag = CommandLine.arguments.firstIndex(of: "--agent-hook") {
            let rest = CommandLine.arguments.dropFirst(flag + 1)
            AgentHook.run(event: rest.first ?? "")
        }
        // The app was called Brimstash before 0.8. Keep its shelf, pins, guides and other files.
        DataFolder.migrateFromOldName()
        let app = NSApplication.shared
        // Hidden mode for the screenshots on the website: render the views with sample data and quit.
        let args = CommandLine.arguments
        if let flag = args.firstIndex(of: "--render-snapshots"), flag + 1 < args.count {
            app.setActivationPolicy(.accessory)
            SnapshotRenderer.run(outputFolder: args[flag + 1])
            exit(0)
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        // Menu bar style app: no Dock icon, no app menu.
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

/// The app's folder in Application Support. Settings (UserDefaults), the Keychain item and the bundle id
/// kept their old names on purpose, so nothing there needs moving.
enum DataFolder {
    static func migrateFromOldName() {
        let fm = FileManager.default
        guard let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let old = base.appendingPathComponent("Brimstash", isDirectory: true)
        let new = base.appendingPathComponent("GoldenNotch", isDirectory: true)
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        // A socket file from the old app can't be reused; the new one is made on launch.
        try? fm.removeItem(at: old.appendingPathComponent("agents.sock"))
        try? fm.moveItem(at: old, to: new)
    }
}
