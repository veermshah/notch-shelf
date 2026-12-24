import AppKit
import SwiftUI

/// What's playing, on the lock screen. Experimental and off until you turn it on: macOS has no public way to put
/// anything there, so this asks the window server directly, with calls looked up at run time. If a macOS
/// update removes them, nothing shows and everything else keeps working. It shows only the song and its buttons,
/// takes no typing, and stays clear of the password field.
@MainActor
final class LockScreenPlayer {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CreateSpace = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private struct Calls {
        let connection: Int32
        let create: CreateSpace
        let setLevel: SetLevel
        let show: ShowSpaces
        let add: AddWindows

        init?() {
            guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
            func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
            guard let main = find("SLSMainConnectionID", MainConnection.self), let create = find("SLSSpaceCreate", CreateSpace.self),
                  let setLevel = find("SLSSpaceSetAbsoluteLevel", SetLevel.self), let show = find("SLSShowSpaces", ShowSpaces.self),
                  let add = find("SLSSpaceAddWindowsAndRemoveFromSpaces", AddWindows.self) else { return nil }
            connection = main()
            self.create = create
            self.setLevel = setLevel
            self.show = show
            self.add = add
        }
    }

    /// Whether this version of macOS still has what the lock screen player needs.
    static var isPossible: Bool { Calls() != nil }

    static let size = CGSize(width: 340, height: 132)
    /// The level macOS uses for notifications over the lock screen: above the wallpaper, below the login window.
    private static let level: Int32 = 400

    private let nowPlaying: NowPlayingService
    private var tokens: [NSObjectProtocol] = []
    private var panel: NSPanel?
    private var space: Int32?
    private var calls: Calls?

    init(nowPlaying: NowPlayingService) {
        self.nowPlaying = nowPlaying
    }

    func update() {
        let wanted = Prefs.lockScreenPlayer && !SnapshotMode.isActive
        if wanted, tokens.isEmpty {
            let center = DistributedNotificationCenter.default()
            tokens = [
                center.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.show() }
                },
                center.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.hide() }
                },
            ]
        } else if !wanted, !tokens.isEmpty {
            for token in tokens { DistributedNotificationCenter.default().removeObserver(token) }
            tokens = []
            hide()
        }
    }

    private func show() {
        guard nowPlaying.track != nil, let screen = NSScreen.screens.first else { return }
        guard let calls = self.calls ?? Calls() else {
            Log.warn("lockscreen", "This version of macOS has no way to show the player on the lock screen")
            return
        }
        self.calls = calls
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // In the lower half, between the clock at the top and the password field at the bottom.
        panel.setFrameOrigin(NSPoint(x: (screen.frame.midX - Self.size.width / 2).rounded(), y: screen.frame.minY + (screen.frame.height * 0.24).rounded()))
        panel.orderFrontRegardless()
        if space == nil {
            let made = calls.create(calls.connection, 1, 0)
            _ = calls.setLevel(calls.connection, made, Self.level)
            _ = calls.show(calls.connection, [NSNumber(value: made)] as CFArray)
            space = made
        }
        if let space { _ = calls.add(calls.connection, space, [NSNumber(value: panel.windowNumber)] as CFArray, 7) }
        Log.info("lockscreen", "Showing what's playing")
    }

    private func hide() {
        panel?.orderOut(nil)
        // A window moved to that space stays there, so the next lock starts with a new one.
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = FirstMouseHostingView(rootView: LockScreenCard(nowPlaying: nowPlaying))
        return panel
    }

    static func preview(_ nowPlaying: NowPlayingService) -> some View { LockScreenCard(nowPlaying: nowPlaying) }
}

private struct LockScreenCard: View {
    @ObservedObject var nowPlaying: NowPlayingService

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let tint = ActivityTint.accent.color(accent: nowPlaying.accent)
        Group {
            if let track = nowPlaying.track {
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        ArtworkView(image: nowPlaying.artwork, fallbackIcon: track.player.icon, size: 52, radius: 10, glow: .clear)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(track.artist).font(.system(size: 12.5)).foregroundStyle(Color.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if track.isPlaying { EqualizerBars(color: tint) }
                    }
                    MediaControls(nowPlaying: nowPlaying, isPlaying: track.isPlaying, size: 19)
                }
                .padding(16)
            }
        }
        .frame(width: LockScreenPlayer.size.width, height: LockScreenPlayer.size.height)
        .foregroundStyle(Color.white)
        .background(shape.fill(Color.black.opacity(0.62)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }
}
