import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let shelf = ShelfStore()
    private let battery = BatteryMonitor()
    private let weather = WeatherService()

    private var notchController: NotchWindowController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var pinItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchWindowController(shelf: shelf, battery: battery, weather: weather)
        controller.onOpenSettings = { [weak self] in self?.openSettings() }
        controller.start()
        notchController = controller

        setUpStatusItem()
        battery.start()
        weather.start()
    }

    // MARK: Menu bar item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "Notch Shelf")

        let menu = NSMenu()

        let pin = NSMenuItem(title: "Keep Panel Open", action: #selector(togglePinned), keyEquivalent: "")
        pin.target = self
        menu.addItem(pin)
        pinItem = pin

        let clear = NSMenuItem(title: "Clear Shelf", action: #selector(clearShelf), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)

        let refresh = NSMenuItem(title: "Refresh Weather", action: #selector(refreshWeather), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)

        menu.addItem(.separator())

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Notch Shelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        item.menu = menu
        statusItem = item
    }

    @objc private func togglePinned() {
        guard let controller = notchController else { return }
        controller.setPinned(!controller.isPinned)
        pinItem?.state = controller.isPinned ? .on : .off
    }

    @objc private func clearShelf() {
        shelf.removeAll()
    }

    @objc private func refreshWeather() {
        weather.refresh()
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    // MARK: Settings window

    func openSettings() {
        if settingsWindow == nil {
            let view = SettingsView(weather: weather, dataFolder: shelf.dataFolder)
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
