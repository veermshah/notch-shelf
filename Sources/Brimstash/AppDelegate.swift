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
    private let caffeinate = CaffeinateService()
    private let eyeBreak = EyeBreakService()
    private let audio = AudioService()
    private let bluetooth = BluetoothService()
    private let shortcuts = ShortcutsService()
    private lazy var notes = NotesStore(folder: shelf.dataFolder)
    private lazy var buddy = BuddyController()
    private lazy var snapper = WindowSnapper()
    private lazy var circleSearch = CircleSearchController(buddy: buddy)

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
            buddy: buddy,
            caffeinate: caffeinate,
            eyeBreak: eyeBreak,
            notes: notes,
            audio: audio,
            bluetooth: bluetooth,
            shortcuts: shortcuts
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
        calendar.startAlerts()
        eyeBreak.start()
        audio.start()
        bluetooth.start()
        snapper.updateHotKeys()
        snapper.onSnap = { [weak self] layout in
            self?.notchController?.showPeek(NotchActivity(symbol: "rectangle.split.2x1.fill", text: layout.title, tint: .white, wide: true), for: 1.2)
        }
        circleSearch.updateHotKey()

        // Settings changed in the Settings window or the welcome tour take effect right away.
        NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged), name: UserDefaults.didChangeNotification, object: nil)

        if !Prefs.onboardingDone {
            showOnboarding()
        }
    }

    @objc private func defaultsChanged() {
        // May arrive on any thread; coalesce and apply on the main thread.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(self.applySettings), object: nil)
            self.perform(#selector(self.applySettings), with: nil, afterDelay: 0.2)
        }
    }

    @objc private func applySettings() {
        // Re-apply cheap settings; each call does nothing if the state already matches.
        snapper.updateHotKeys()
        circleSearch.updateHotKey()
        buddy.updateHotKey()
        if Prefs.bluetoothEnabled { bluetooth.start() } else { bluetooth.stop() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        caffeinate.stop()
    }

    /// Files opened with Brimstash (for example `open -a "Brimstash" file.pdf`) go on the shelf.
    func application(_ sender: NSApplication, open urls: [URL]) {
        shelf.add(urls: urls)
    }

    // MARK: Menu bar item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "Brimstash")

        let menu = NSMenu()
        menu.autoenablesItems = false

        let pin = addItem(to: menu, title: "Keep Panel Open", action: #selector(togglePinned), key: "")
        pinItem = pin
        addItem(to: menu, title: "Add Files to Shelf…", action: #selector(addFiles), key: "")
        addItem(to: menu, title: "Clear Shelf", action: #selector(clearShelf), key: "")
        menu.addItem(.separator())
        addItem(to: menu, title: "Ask Buddy…", action: #selector(openBuddy), key: "")
        addItem(to: menu, title: "Circle to Search", action: #selector(startCircleSearch), key: "")
        addItem(to: menu, title: "Start 25-Minute Timer", action: #selector(startFocusTimer), key: "")
        addItem(to: menu, title: "Keep Mac Awake", action: #selector(toggleCaffeinate), key: "")
        addItem(to: menu, title: "Refresh Weather", action: #selector(refreshWeather), key: "")
        menu.addItem(.separator())
        addItem(to: menu, title: "Settings…", action: #selector(openSettingsFromMenu), key: ",")
        addItem(to: menu, title: "Welcome Tour…", action: #selector(showOnboarding), key: "")
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Brimstash", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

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

    @objc private func startCircleSearch() {
        circleSearch.begin()
    }

    @objc private func toggleCaffeinate(_ sender: NSMenuItem) {
        caffeinate.toggle()
        sender.state = caffeinate.isActive ? .on : .off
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
                bluetooth: bluetooth,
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
                bluetooth: bluetooth,
                dataFolder: shelf.dataFolder,
                onShelfRetentionChange: { [weak self] in self?.shelf.refresh() }
            )
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Brimstash Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
