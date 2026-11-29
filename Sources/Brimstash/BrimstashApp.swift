import AppKit

@main
enum BrimstashMain {
    @MainActor
    static func main() {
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
