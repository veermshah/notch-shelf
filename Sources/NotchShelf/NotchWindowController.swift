import AppKit
import Combine
import SwiftUI

/// Shared state between the window controller and the SwiftUI views.
final class NotchViewModel: ObservableObject {
    @Published var isExpanded = false
    @Published var isDropTargeted = false
    @Published var isPinned = false
    @Published var hasNotch = true
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var topInset: CGFloat = 32
    @Published var shelfCount = 0

    static let contentHeight: CGFloat = 128
    static let expandedWidth: CGFloat = 640

    var collapsedSize: CGSize {
        if hasNotch {
            // Grow a little past the notch when the shelf holds files, so the count is visible.
            return CGSize(width: notchSize.width + (shelfCount > 0 ? 72 : 0), height: notchSize.height)
        }
        return CGSize(width: shelfCount > 0 ? 200 : notchSize.width, height: shelfCount > 0 ? 22 : notchSize.height)
    }

    var expandedSize: CGSize {
        CGSize(width: max(Self.expandedWidth, notchSize.width + 240), height: topInset + Self.contentHeight)
    }
}

/// Owns the notch panel: places it, expands it on hover or file drag, and collapses it when the pointer leaves.
@MainActor
final class NotchWindowController: NSObject {
    var onOpenSettings: (() -> Void)?

    private let shelf: ShelfStore
    private let battery: BatteryMonitor
    private let weather: WeatherService
    private let model = NotchViewModel()

    private var panel: NotchPanel?
    private var screen: NSScreen?
    private var pollTimer: Timer?
    private var outsideSince: Date?
    private var cancellables = Set<AnyCancellable>()

    var isPinned: Bool { model.isPinned }

    init(shelf: ShelfStore, battery: BatteryMonitor, weather: WeatherService) {
        self.shelf = shelf
        self.battery = battery
        self.weather = weather
        super.init()
    }

    func start() {
        layout()

        shelf.$items
            .map { $0.count }
            .removeDuplicates()
            .sink { [weak self] count in
                guard let self else { return }
                self.model.shelfCount = count
                if !self.model.isExpanded { self.applyFrame() }
            }
            .store(in: &cancellables)

        model.$isDropTargeted
            .removeDuplicates()
            .sink { [weak self] targeted in
                guard let self, targeted else { return }
                // Defer so we never change state in the middle of a SwiftUI update.
                self.perform(#selector(self.expandForDrop), with: nil, afterDelay: 0)
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        // Polling the pointer position needs no permissions (unlike global event monitors for some events)
        // and keeps working while you drag a file from another app.
        let timer = Timer(timeInterval: 0.08, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func setPinned(_ pinned: Bool) {
        model.isPinned = pinned
        if pinned { expand() }
    }

    // MARK: Layout

    @objc private func screensChanged() {
        layout()
    }

    private func layout() {
        guard let geometry = NotchGeometry.current() else { return }
        screen = geometry.screen
        model.hasNotch = geometry.hasNotch
        model.notchSize = geometry.notchSize
        model.topInset = geometry.topInset

        if panel == nil {
            let newPanel = NotchPanel(contentRect: frame(for: model.collapsedSize))
            let root = NotchRootView(
                model: model,
                shelf: shelf,
                battery: battery,
                weather: weather,
                openSettings: { [weak self] in self?.onOpenSettings?() }
            )
            let hosting = FirstMouseHostingView(rootView: root)
            hosting.sizingOptions = []
            newPanel.contentView = hosting
            panel = newPanel
        }

        applyFrame()
        panel?.orderFrontRegardless()
    }

    private func frame(for size: CGSize) -> NSRect {
        guard let screen else { return .zero }
        let f = screen.frame
        return NSRect(
            x: (f.midX - size.width / 2).rounded(),
            y: f.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    private func applyFrame() {
        guard let panel else { return }
        let size = model.isExpanded ? model.expandedSize : model.collapsedSize
        panel.setFrame(frame(for: size), display: true)
    }

    // MARK: Expand and collapse

    @objc private func expandForDrop() {
        expand()
    }

    private func expand() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
        outsideSince = nil
        guard !model.isExpanded, let panel else { return }
        // Grow the window first (it is transparent), then animate the black shape inside it.
        panel.setFrame(frame(for: model.expandedSize), display: true)
        shelf.refresh()
        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
            model.isExpanded = true
        }
    }

    private func collapse() {
        guard model.isExpanded else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) {
            model.isExpanded = false
        }
        // Shrink the window after the shape has animated back into the notch.
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(finishCollapse), object: nil)
        perform(#selector(finishCollapse), with: nil, afterDelay: 0.4)
    }

    @objc private func finishCollapse() {
        if !model.isExpanded { applyFrame() }
    }

    // MARK: Pointer tracking

    @objc private func tick() {
        guard let screen, panel != nil else { return }
        let point = NSEvent.mouseLocation

        if model.isExpanded {
            let area = frame(for: model.expandedSize).insetBy(dx: -6, dy: -6)
            if area.contains(point) || model.isDropTargeted || model.isPinned {
                outsideSince = nil
                return
            }
            if let since = outsideSince {
                if Date().timeIntervalSince(since) > 0.3 {
                    outsideSince = nil
                    collapse()
                }
            } else {
                outsideSince = Date()
            }
        } else {
            // A slightly larger target than the notch itself, but never reaching onto a screen above this one.
            let area = frame(for: model.collapsedSize).insetBy(dx: -10, dy: -10)
            if area.contains(point) && point.y <= screen.frame.maxY {
                expand()
            }
        }
    }
}
