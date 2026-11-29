import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A teleprompter strip just under the notch, close to the camera so your eyes stay near the lens.
/// It's hidden from screen sharing and recordings (most apps respect this; a few capture tools may not).
@MainActor
final class TeleprompterController: NSObject, ObservableObject {
    static let hotKeyID: UInt32 = 4

    @Published private(set) var script = ""
    @Published private(set) var isShowing = false
    @Published private(set) var isPlaying = false
    @Published var isHovering = false {
        didSet { if isHovering != oldValue { hoverChanged() } }
    }
    /// Where the scroll was when it last paused, in points.
    @Published private(set) var pausedOffset: CGFloat = 0
    /// When playback last started (nil while paused).
    @Published private(set) var playStartedAt: Date?

    @Published var speed: Double = Prefs.prompterSpeed {
        didSet { save(Prefs.Extra.prompterSpeed, speed); rebase(oldSpeed: oldValue) }
    }
    @Published var fontSize: Double = Prefs.prompterSize {
        didSet { save(Prefs.Extra.prompterSize, fontSize) }
    }
    @Published var width: Double = Prefs.prompterWidth {
        didSet { save(Prefs.Extra.prompterWidth, width); placeWindow() }
    }

    private var panel: NotchPanel?
    private var keyMonitor: Any?
    private var wasPlayingBeforeHover = false

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(hotKeyPressed(_:)), name: HotKeyCenter.pressed, object: nil)
        updateHotKey()
    }

    func updateHotKey() {
        HotKeyCenter.shared.register(id: Self.hotKeyID, keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey))
    }

    @objc private func hotKeyPressed(_ note: Notification) {
        guard (note.userInfo?["id"] as? UInt32) == Self.hotKeyID else { return }
        if isShowing { togglePlay() } else { startWithFallback() }
    }

    /// The current offset, counting time played since the last start.
    func offset(at date: Date) -> CGFloat {
        guard let playStartedAt else { return pausedOffset }
        return pausedOffset + CGFloat(date.timeIntervalSince(playStartedAt) * speed)
    }

    // MARK: Starting and stopping

    /// Starts with the given text (a note, or the clipboard).
    func start(with text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if isShowing { rememberPosition() }
        script = trimmed
        pausedOffset = CGFloat(Prefs.prompterPosition(for: trimmed))
        playStartedAt = nil
        isPlaying = false
        show()
        // A short beat before scrolling so you can find your place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.isShowing, !self.isPlaying, !self.isHovering else { return }
            self.play()
        }
    }

    /// The shortcut with nothing showing: use the clipboard if it holds text, otherwise the note.
    var fallbackText: () -> String = { "" }

    func startWithFallback() {
        let clip = NSPasteboard.general.string(forType: .string) ?? ""
        start(with: clip.count > 40 ? clip : fallbackText())
    }

    func togglePlay() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard isShowing, !isPlaying else { return }
        playStartedAt = Date()
        isPlaying = true
    }

    func pause() {
        guard isPlaying else { return }
        pausedOffset = offset(at: Date())
        playStartedAt = nil
        isPlaying = false
        rememberPosition()
    }

    /// Moves the text up or down by a few lines.
    func nudge(lines: Int) {
        let step = CGFloat(fontSize * 1.4) * CGFloat(lines)
        pausedOffset = max(0, offset(at: Date()) + step)
        if isPlaying { playStartedAt = Date() }
        rememberPosition()
    }

    func restart() {
        pausedOffset = 0
        if isPlaying { playStartedAt = Date() }
        rememberPosition()
    }

    func close() {
        pause()
        rememberPosition()
        isShowing = false
        panel?.orderOut(nil)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Sample state for rendered screenshots (no window).
    func preview(script sample: String, offset: CGFloat) {
        script = sample
        pausedOffset = offset
        isShowing = true
    }

    /// Called by the view when the text has scrolled past its end.
    func reachedEnd() {
        guard isPlaying else { return }
        pause()
    }

    private func hoverChanged() {
        if isHovering {
            wasPlayingBeforeHover = isPlaying
            pause()
        } else if wasPlayingBeforeHover {
            wasPlayingBeforeHover = false
            play()
        }
    }

    private func rebase(oldSpeed: Double) {
        // Keep the text where it is when the speed changes mid-scroll.
        guard let start = playStartedAt else { return }
        pausedOffset += CGFloat(Date().timeIntervalSince(start) * oldSpeed)
        playStartedAt = Date()
    }

    private func rememberPosition() {
        guard !script.isEmpty else { return }
        Prefs.setPrompterPosition(Double(offset(at: Date())), for: script)
    }

    private func save(_ key: String, _ value: Double) {
        Prefs.defaults.set(value, forKey: key)
    }

    // MARK: Window

    private func show() {
        if panel == nil {
            // Same kind of panel as the notch: it can take Space and arrow keys after a click without activating GoldenNotch.
            let strip = NotchPanel(contentRect: .zero)
            strip.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
            strip.hasShadow = true
            // Hidden from screen sharing and recordings.
            strip.sharingType = .none
            let host = FirstMouseHostingView(rootView: PrompterView(prompter: self))
            strip.contentView = host
            panel = strip
        }
        isShowing = true
        placeWindow()
        panel?.orderFrontRegardless()
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isShowing, event.window === self.panel else { return event }
                return self.handleKey(event) ? nil : event
            }
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Space: togglePlay()
        case kVK_UpArrow: nudge(lines: -2)
        case kVK_DownArrow: nudge(lines: 2)
        case kVK_LeftArrow: speed = max(10, speed - 5)
        case kVK_RightArrow: speed = min(200, speed + 5)
        case kVK_Escape: close()
        default: return false
        }
        return true
    }

    static let height: CGFloat = 150

    private func placeWindow() {
        guard let panel, let screen = NotchGeometry.preferredScreen() else { return }
        let frame = screen.frame
        let top = frame.maxY - max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
        let w = CGFloat(width)
        panel.setFrame(NSRect(x: frame.midX - w / 2, y: top - Self.height, width: w, height: Self.height), display: true)
    }
}

extension Prefs {
    static var prompterSpeed: Double { defaults.object(forKey: Extra.prompterSpeed) as? Double ?? 40 }
    static var prompterSize: Double { defaults.object(forKey: Extra.prompterSize) as? Double ?? 22 }
    static var prompterWidth: Double { defaults.object(forKey: Extra.prompterWidth) as? Double ?? 460 }

    /// Positions are kept per script, by a hash of its text, for the last 20 scripts.
    static func prompterPosition(for script: String) -> Double {
        let positions = defaults.dictionary(forKey: Extra.prompterPositions) as? [String: Double] ?? [:]
        return positions[scriptKey(script)] ?? 0
    }

    static func setPrompterPosition(_ offset: Double, for script: String) {
        var positions = defaults.dictionary(forKey: Extra.prompterPositions) as? [String: Double] ?? [:]
        positions[scriptKey(script)] = offset
        if positions.count > 20 {
            // Drop arbitrary old entries; positions are only a convenience.
            for key in positions.keys.prefix(positions.count - 20) { positions.removeValue(forKey: key) }
        }
        defaults.set(positions, forKey: Extra.prompterPositions)
    }

    private static func scriptKey(_ script: String) -> String {
        // FNV-1a, stable across launches (Swift's hashValue isn't).
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in script.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}

/// The strip itself: black, rounded at the bottom like the notch, text scrolling up.
struct PrompterView: View {
    @ObservedObject var prompter: TeleprompterController
    @State private var textHeight: CGFloat = 0

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: 0, bottomRadius: 18)
                .fill(Color.black)

            // An overlay on a fixed-size clear view, so the long text never changes the strip's size.
            Color.clear
                .overlay(alignment: .top) {
                    if prompter.isPlaying {
                        TimelineView(.animation) { context in
                            scrollingText(offset: prompter.offset(at: context.date))
                        }
                    } else {
                        scrollingText(offset: prompter.pausedOffset)
                    }
                }
                .clipped()
            .mask(
                // One band in the middle reads brightest, so your eyes know where to look.
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.35), location: 0.15),
                    .init(color: .black, location: 0.35),
                    .init(color: .black, location: 0.6),
                    .init(color: .black.opacity(0.35), location: 0.85),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .clipShape(NotchShape(topRadius: 0, bottomRadius: 18))

            if prompter.isHovering || !prompter.isPlaying {
                controls
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .frame(width: CGFloat(prompter.width), height: TeleprompterController.height)
        .onHover { prompter.isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: prompter.isHovering)
        .environment(\.colorScheme, .dark)
    }

    private func scrollingText(offset: CGFloat) -> some View {
        Text(prompter.script)
            .font(.system(size: CGFloat(prompter.fontSize), weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .lineSpacing(CGFloat(prompter.fontSize) * 0.3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 22)
            .background(GeometryReader { proxy in
                Color.clear.preference(key: PrompterHeightKey.self, value: proxy.size.height)
            })
            .onPreferenceChange(PrompterHeightKey.self) { textHeight = $0 }
            // Starts just under the camera and moves up.
            .offset(y: 46 - offset)
            .onChange(of: offset > textHeight + 20) { past in
                if past { prompter.reachedEnd() }
            }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            control(prompter.isPlaying ? "pause.fill" : "play.fill", help: "Play or pause (Space)") { prompter.togglePlay() }
            control("backward.end.fill", help: "Back to the top") { prompter.restart() }
            Divider().frame(height: 14).overlay(Color.white.opacity(0.15))
            control("tortoise.fill", help: "Slower (Left arrow)") { prompter.speed = max(10, prompter.speed - 5) }
            control("hare.fill", help: "Faster (Right arrow)") { prompter.speed = min(200, prompter.speed + 5) }
            Divider().frame(height: 14).overlay(Color.white.opacity(0.15))
            control("textformat.size.smaller", help: "Smaller text") { prompter.fontSize = max(14, prompter.fontSize - 2) }
            control("textformat.size.larger", help: "Larger text") { prompter.fontSize = min(44, prompter.fontSize + 2) }
            control("arrow.left.and.right", help: "Wider or narrower") {
                prompter.width = prompter.width >= 640 ? 380 : prompter.width + 130
            }
            Divider().frame(height: 14).overlay(Color.white.opacity(0.15))
            control("xmark", help: "Close (Esc)") { prompter.close() }
            Image(systemName: "eye.slash")
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
                .help("Hidden from screen sharing")
                .padding(.trailing, 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func control(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.85))
        .help(help)
    }
}

private struct PrompterHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
