import AppKit
import Sparkle

/// In-app updates with Sparkle 2: checks at most once a day, downloads quietly, installs when you quit
/// or when you press Restart to Update. No pop-up nags. Off entirely in builds without a signing key.
final class UpdateService: NSObject, ObservableObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    /// The version that's downloaded and waiting, if any.
    @Published private(set) var readyVersion: String?

    private var controller: SPUStandardUpdaterController?
    private var installNow: (() -> Void)?

    /// Builds made without a public key in Info.plist can't verify updates, so they don't look for any.
    var isAvailable: Bool { controller != nil }

    override init() {
        super.init()
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !key.isEmpty, !SnapshotMode.isActive else { return }
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        applySettings()
        controller?.startUpdater()
    }

    func applySettings() {
        guard let updater = controller?.updater else { return }
        updater.automaticallyChecksForUpdates = Prefs.autoUpdate
        updater.automaticallyDownloadsUpdates = Prefs.autoUpdate
        updater.updateCheckInterval = 24 * 60 * 60
    }

    func checkNow() {
        controller?.checkForUpdates(nil)
    }

    func restartToUpdate() {
        installNow?()
    }

    // MARK: SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        DispatchQueue.main.async {
            self.installNow = immediateInstallHandler
            self.readyVersion = version
        }
        // true: we show it ourselves (a dot in Settings), so Sparkle shows nothing.
        return true
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        DispatchQueue.main.async {
            self.installNow = nil
            self.readyVersion = nil
        }
    }

    // MARK: SPUStandardUserDriverDelegate

    /// Brimstash lives in the menu bar, so scheduled reminders stay quiet instead of popping a window.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }
}
