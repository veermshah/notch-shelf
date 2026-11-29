import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let shelf = ShelfStore()
    private let battery = BatteryMonitor()
    private let weather = WeatherService()
    private let nowPlaying = NowPlayingService()
    private let calendar = CalendarService()
    private let clipboard = ClipboardHistory()
    private let timer = TimerService()
    private lazy var buddy = BuddyController()

    private var notchController: NotchWindowController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var pinItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let services = NotchServices(
            shelf: shelf,
            battery: battery,
            weather: weather,
            nowPlaying: nowPlaying,
            calendar: calendar,
            clipboard: clipboard,
            timer: timer,
            buddy: buddy
        )
        let controller = NotchWindowController(services: services)
        controller.onOpenSettings = { [weak self] in self?.openSettings() }
        controller.start()
        notchController = controller

        setUpStatusItem()
        battery.start()
        weather.start()
        nowPlaying.start()
        clipboard.start()
        calendar.refresh()

        if !Prefs.onboardingDone {
            showOnboarding()
        }
    }

    /// Files opened with Notch Shelf (for example `open -a "Notch Shelf" file.pdf`) go on the shelf.
    func application(_ sender: NSApplication, open urls: [URL]) {
        shelf.add(urls: urls)
    }

    // MARK: Menu bar item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "Notch Shelf")

        let menu = NSMenu()
        menu.autoenablesItems = false

        let pin = addItem(to: menu, title: "Keep Panel Open", action: #selector(togglePinned), key: "")
        pinItem = pin
        addItem(to: menu, title: "Add Files to Shelf…", action: #selector(addFiles), key: "")
        addItem(to: menu, title: "Clear Shelf", action: #selector(clearShelf), key: "")
        menu.addItem(.separator())
        addItem(to: menu, title: "Ask Buddy…", action: #selector(openBuddy), key: "")
        addItem(to: menu, title: "Start 25-Minute Timer", action: #selector(startFocusTimer), key: "")
        addItem(to: menu, title: "Refresh Weather", action: #selector(refreshWeather), key: "")
        menu.addItem(.separator())
        addItem(to: menu, title: "Settings…", action: #selector(openSettingsFromMenu), key: ",")
        addItem(to: menu, title: "Welcome Tour…", action: #selector(showOnboarding), key: "")
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Notch Shelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        item.menu = menu
        statusItem = item
    }

    @discardableResult
    private func addItem(to menu: NSMenu, title: String, action: Selector, key: String) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.target = self
        menu.addItem(menuItem)
        return menuItem
    }

    @objc private func togglePinned() {
        guard let controller = notchController else { return }
        controller.setPinned(!controller.isPinned)
        pinItem?.state = controller.isPinned ? .on : .off
    }

    @objc private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "Add to Shelf"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            shelf.add(urls: panel.urls)
        }
    }

    @objc private func clearShelf() {
        shelf.removeAll()
    }

    @objc private func openBuddy() {
        notchController?.show(tab: .buddy, holdFor: 10)
    }

    @objc private func startFocusTimer() {
        timer.start(minutes: 25)
    }

    @objc private func refreshWeather() {
        weather.refresh()
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    // MARK: Onboarding

    @objc func showOnboarding() {
        if onboardingWindow == nil {
            let view = OnboardingView(
                weather: weather,
                calendar: calendar,
                buddy: buddy,
                onFinish: { [weak self] in self?.finishOnboarding() }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            onboardingWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    private func finishOnboarding() {
        Prefs.onboardingDone = true
        onboardingWindow?.close()
        onboardingWindow = nil
        // Show off the notch once so it's obvious where everything lives.
        notchController?.show(tab: .home, holdFor: 4)
    }

    // MARK: Settings window

    func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(
                weather: weather,
                calendar: calendar,
                buddy: buddy,
                dataFolder: shelf.dataFolder,
                onShelfRetentionChange: { [weak self] in self?.shelf.refresh() }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Notch Shelf Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
