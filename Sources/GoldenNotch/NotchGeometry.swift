import AppKit

/// Where the notch is, or where a stand-in should go on Macs without one.
struct NotchGeometry {
    let screen: NSScreen
    let hasNotch: Bool
    /// Size of the physical notch (or the small lip used when there is no notch).
    let notchSize: CGSize
    /// How far down from the top of the screen the expanded content should start.
    let topInset: CGFloat

    /// The display GoldenNotch lives on by default: the one with a notch, then the main display.
    static func preferredScreen() -> NSScreen? {
        let screens = NSScreen.screens
        return screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens.first
    }

    static func current() -> NotchGeometry? {
        preferredScreen().map(make(for:))
    }

    static func make(for screen: NSScreen) -> NotchGeometry {

        let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)

        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            let height = screen.safeAreaInsets.top
            return NotchGeometry(
                screen: screen,
                hasNotch: true,
                notchSize: CGSize(width: width, height: height),
                topInset: height
            )
        }

        // No notch (older MacBook, external display, or lid closed): use a thin lip at the top center.
        return NotchGeometry(
            screen: screen,
            hasNotch: false,
            notchSize: CGSize(width: 150, height: 8),
            topInset: menuBarHeight
        )
    }
}
