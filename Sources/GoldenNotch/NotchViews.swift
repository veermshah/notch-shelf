import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: Root

struct NotchRootView: View {
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void

    var body: some View {
        let size = model.isExpanded ? model.expandedSize : model.collapsedSize
        let bottomRadius: CGFloat = model.isExpanded ? 30 : (model.activity?.detail != nil ? 18 : (model.hasNotch ? 11 : 7))
        // On a display without a notch the closed state is a small floating pill instead of a fake notch.
        let shape = (model.hasNotch || model.isExpanded)
            ? AnyShape(NotchShape(topRadius: model.earRadius, bottomRadius: bottomRadius))
            : AnyShape(Capsule())

        ZStack(alignment: .top) {
            shape.fill(Color.black)

            if model.isExpanded {
                ExpandedView(model: model, services: services, openSettings: openSettings)
                    .padding(.horizontal, model.earRadius)
                    .transition(.blurScale)
            } else if let activity = model.activity {
                CollapsedActivityView(
                    activity: activity,
                    model: model,
                    nowPlaying: services.nowPlaying
                )
                .padding(.horizontal, model.earRadius)
                .frame(height: size.height, alignment: .top)
                .transition(.blurScale)
            }
        }
        // Top-aligned, so a tab that's a little too tall can never push the tab row up.
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .overlay(
            shape.stroke(Color.white.opacity(model.isDropTargeted ? 0.35 : 0), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(model.isExpanded ? 0.55 : 0), radius: 16, y: 8)
        .contentShape(Rectangle())
        .onTapGesture {
            // With hover-to-open turned off, a click opens it.
            if !model.isExpanded { model.requestExpand?() }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $model.isDropTargeted) { providers in
            services.shelf.add(providers: providers)
            return true
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

/// The notch outline: flat along the top edge of the screen with small outward curves where it meets it,
/// and rounded corners at the bottom, like the camera housing itself.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = min(topRadius, rect.width / 4, rect.height / 4)
        let bottom = min(bottomRadius, (rect.width - top * 2) / 2, rect.height - top)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top, y: rect.minY + top),
            control: CGPoint(x: rect.minX + top, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
            control: CGPoint(x: rect.minX + top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
            control: CGPoint(x: rect.maxX - top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - top, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: Collapsed live activity

/// Icon or album art on the left of the notch, text, a meter or an equalizer on the right.
/// The middle sits behind the camera housing, so nothing is drawn there. A banner line can drop down below.
struct CollapsedActivityView: View {
    let activity: NotchActivity
    @ObservedObject var model: NotchViewModel
    @ObservedObject var nowPlaying: NowPlayingService

    var body: some View {
        let tint = activity.tint.color(accent: nowPlaying.accent)
        let side = model.collapsedSideWidth
        let rowHeight = model.hasNotch ? model.notchSize.height : 24

        VStack(spacing: 0) {
            if !model.hasNotch, activity.detail != nil {
                // No camera to wrap around: one row with the icon, the banner text and the wing text.
                HStack(spacing: 8) {
                    leading(tint: tint)
                    bannerText
                        .frame(maxWidth: .infinity, alignment: .leading)
                    trailing(tint: tint)
                }
                .padding(.horizontal, 20)
                .frame(height: 30)
            } else {
                HStack(spacing: 0) {
                    leading(tint: tint)
                        .padding(.leading, Self.inset)
                        .frame(width: side, alignment: .leading)
                    if model.hasNotch { Spacer(minLength: 0) }
                    trailing(tint: tint)
                        .padding(.trailing, Self.inset)
                        .frame(width: side, alignment: .trailing)
                }
                .frame(height: rowHeight)

                if activity.detail != nil {
                    bannerText
                        .padding(.horizontal, 18)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .transition(Motion.reduced ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }
            if let code = activity.code {
                // The command itself. A chain or a long one shows its first part and how much more,
                // so nothing hidden can be approved from the keyboard.
                HStack(spacing: 6) {
                    Text(code)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let more = activity.codeMore {
                        Text(more)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.95))
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, model.hasNotch ? 18 : 20)
                .frame(height: 20)
                if let hint = activity.keyHint {
                    Text(hint)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                        .frame(height: 16)
                }
                Spacer(minLength: 0).frame(height: 6)
            }
        }
    }

    private var bannerText: some View {
        (Text(activity.detail ?? "")
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(Color.white.opacity(0.95))
         + Text(activity.subtitle.map { "  ·  \($0)" } ?? "")
            .font(.system(size: 12))
            .foregroundColor(Color.white.opacity(0.6)))
            .lineLimit(1)
            .truncationMode(.tail)
    }

    /// Space between the content and the outer edge of each wing, the same on both sides.
    static let inset: CGFloat = 14

    @ViewBuilder
    private func leading(tint: Color) -> some View {
        if activity.showsArtwork, let art = nowPlaying.artwork {
            Image(nsImage: art)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else if let deadline = activity.deadline {
            DeadlineRing(deadline: deadline, tint: tint, symbol: activity.symbol)
        } else if activity.symbol == ClaudeMark.symbolName {
            // Claude usage shows just its numbers, no icon.
            Color.clear.frame(width: 20, height: 20)
        } else {
            Image(systemName: activity.symbol)
                .font(.system(size: activity.kind == .privacy ? 12 : 14, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(tint, tint)
                .frame(width: 20, height: 20)
        }
    }

    private var showsPrivacyDot: Bool {
        activity.kind != .privacy && Prefs.privacyDot && (model.micInUse || model.cameraInUse)
    }

    @ViewBuilder
    private func trailing(tint: Color) -> some View {
        HStack(spacing: 8) {
            trailingContent(tint: tint)
            if showsPrivacyDot {
                PrivacyDot()
                    .help(model.cameraInUse ? "The camera is on" : "The microphone is on")
            }
        }
    }

    @ViewBuilder
    private func trailingContent(tint: Color) -> some View {
        if activity.kind == .privacy {
            EmptyView()
        } else if activity.kind == .claude || activity.quietNumbers {
            // Always on screen, so it stays quiet: two numbers the same size in soft gray,
            // amber or red only when a limit is getting close.
            let warning = activity.tint == .yellow || activity.tint == .needsYou
            HStack(spacing: 7) {
                ForEach(Array(activity.text.components(separatedBy: " · ").enumerated()), id: \.offset) { _, part in
                    Text(part)
                        .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(warning ? tint : Color.white.opacity(0.5))
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(.numericText())
                }
            }
        } else if let level = activity.level {
            HStack(spacing: 6) {
                LevelMeter(level: level, tint: tint)
                    .frame(width: 30, height: 6)
                Text(activity.text.isEmpty ? "\(Int((level * 100).rounded()))" : activity.text)
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.9))
                        .lineLimit(1)
                        .fixedSize()
            }
        } else if activity.showsBars {
            EqualizerBars(color: tint)
        } else if activity.detail != nil, activity.tint != .needsYou, activity.kind != .meeting, activity.kind != .events {
            // With a banner below, the banner is the news; the wing text is just a quiet label.
            Text(activity.text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.6))
                .lineLimit(1)
                .fixedSize()
        } else {
            Text(activity.text)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(activity.tint == .white || activity.kind == .events ? Color.white.opacity(0.92) : tint)
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText())
        }
    }
}

/// The tab's name, shown right away under its icon while the pointer is on it.
struct TabNameTag: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color(white: 0.2)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
            .fixedSize()
            .allowsHitTesting(false)
    }
}

/// The small orange dot that means the mic or a camera is on.
struct PrivacyDot: View {
    var body: some View {
        Circle()
            .fill(ActivityTint.privacy.color())
            .frame(width: 6, height: 6)
    }
}

/// A symbol in a ring that drains until an answer is due. One animation, no timer.
struct DeadlineRing: View {
    let deadline: Date
    let tint: Color
    let symbol: String
    @State private var remaining: CGFloat = 1
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 2)
            Circle()
                .trim(from: 0, to: remaining)
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(tint)
                .scaleEffect(pulse ? 1.12 : 1)
        }
        .frame(width: 20, height: 20)
        .onAppear {
            let left = deadline.timeIntervalSinceNow
            remaining = left > 0 ? 1 : 0
            guard left > 0 else { return }
            withAnimation(.linear(duration: left)) { remaining = 0 }
            if !Motion.reduced {
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
            }
        }
    }
}

struct LevelMeter: View {
    let level: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.22))
                Capsule()
                    .fill(tint)
                    .frame(width: max(proxy.size.height, proxy.size.width * min(max(level, 0), 1)))
                    .opacity(level > 0.001 ? 1 : 0)
            }
        }
        .animation(Motion.spring(response: 0.25, dampingFraction: 0.8), value: level)
    }
}

struct EqualizerBars: View {
    let color: Color
    var barCount = 4
    var maxHeight: CGFloat = 12

    var body: some View {
        if Motion.reduced {
            // Still bars with Reduce motion: no movement, and no redrawing six times a second.
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<barCount, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: maxHeight * [0.45, 0.8, 0.6, 1.0][index % 4])
                }
            }
            .frame(height: maxHeight + 2)
        } else {
            animated
        }
    }

    private var animated: some View {
        TimelineView(.periodic(from: .now, by: 0.16)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<barCount, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: 3 + (maxHeight - 3) * abs(sin(t * 2.7 + Double(index) * 1.7) * cos(t * 1.3 + Double(index))))
                }
            }
            .animation(.easeInOut(duration: 0.16), value: t)
        }
        .frame(height: maxHeight + 2)
    }
}

// MARK: Expanded panel

struct ExpandedView: View {
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TopBar(model: model, services: services, openSettings: openSettings)
                .zIndex(2)
                .frame(height: model.topInset)

            TabRow(model: model)
                .zIndex(1)
                .frame(height: NotchViewModel.tabRowHeight)

            ZStack(alignment: .topLeading) {
                content
                    .id(model.tab)
                    .transition(.asymmetric(
                        insertion: Motion.reduced ? .opacity : .opacity.combined(with: .offset(y: 6)),
                        removal: .opacity
                    ))
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(Color.white)
    }

    @ViewBuilder
    private var content: some View {
        switch model.tab {
        case .home:
            HomeTab(services: services, openSettings: openSettings, showTab: show)
        case .search:
            SearchTab(launcher: services.launcher, model: model, services: services, openSettings: openSettings,
                      showTab: show, close: { NotificationCenter.default.post(name: .notchDismiss, object: nil) })
        case .music:
            MusicTab(nowPlaying: services.nowPlaying, audio: services.audio)
        case .shelf:
            ShelfTab(shelf: services.shelf, model: model, isDropTargeted: model.isDropTargeted)
        case .screenshots:
            ScreenshotsTab(store: ScreenshotStore.shared, shelf: services.shelf)
        case .calendar:
            CalendarTab(calendar: services.calendar)
        case .notes:
            NotesTab(notes: services.notes, model: model, prompter: services.prompter)
        case .todos:
            TodosTab(store: TodoStore.shared, model: model)
        case .clipboard:
            ClipboardTab(clipboard: services.clipboard, model: model, paste: { entry, plain in
                ClipboardPaster.paste(entry, plain: plain, clipboard: services.clipboard, model: model)
            })
        case .timer:
            TimerTab(timer: services.timer, eyeBreak: services.eyeBreak)
        case .controls:
            ControlsTab(services: services)
        case .system:
            SystemTab(stats: services.system, battery: services.battery)
        case .agents:
            AgentsTab(agents: services.agents, openSettings: openSettings)
        case .mirror:
            MirrorTab()
        case .buddy:
            BuddyTab(buddy: services.buddy, model: model, openSettings: openSettings)
        }
    }

    private func show(_ tab: NotchTab) {
        withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.85)) { model.tab = tab }
    }
}

/// The name of the open tab to the left of the notch, status and settings to the right.
struct TopBar: View {
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void

    var body: some View {
        let free: CGFloat = model.expandedSize.width - model.earRadius * 2 - model.notchSize.width
        let side: CGFloat = max(free / 2, 0)
        HStack(spacing: 0) {
            // Search lives here instead of in the tab row: one click or Control-Option-K.
            Group {
                if model.tabs.contains(.search) {
                    Button {
                        withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.82)) { model.tab = .search }
                        model.searchFocusRequest += 1
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Search")
                                .font(.system(size: 11.5, weight: .medium))
                            Text("⌃⌥K")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(Color(white: 0.5))
                        }
                        .foregroundStyle(model.tab == .search ? Color.white : Color(white: 0.7))
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(model.tab == .search ? 0.16 : 0.08)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Search apps, files, commands and every part of GoldenNotch")
                    .accessibilityLabel("Search")
                }
            }
            .padding(.leading, 16)
            .frame(width: side, alignment: .leading)

            Spacer(minLength: 0)

            StatusCluster(model: model, services: services, openSettings: openSettings)
                .padding(.trailing, 16)
                .frame(width: side, alignment: .trailing)
        }
    }
}

/// Every tab as an icon with its name, spread across the full width under the notch.
struct TabRow: View {
    @ObservedObject var model: NotchViewModel
    @Namespace private var tabSpace

    var body: some View {
        // Search has its own button beside the notch.
        let tabs = model.tabs.filter { $0 != .search }
        let count = CGFloat(max(tabs.count, 1))
        let room: CGFloat = model.expandedSize.width - 28
        let tabWidth: CGFloat = min(84, room / count)
        // Names need about 52 points; with many tabs on a compact panel only the open tab keeps its name.
        let showNames = tabWidth >= 46
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let selected = model.tab == tab
                let hovered = model.hoveredTab == tab
                Button {
                    withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.82)) { model.tab = tab }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .frame(height: 17)
                        if showNames {
                            Text(tab.shortTitle)
                                .font(.system(size: 9.5, weight: selected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }
                    .frame(width: tabWidth - 4, height: 34)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.white.opacity(0.16))
                                .matchedGeometryEffect(id: "tab", in: tabSpace)
                        } else if hovered {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.07))
                        }
                    }
                    .foregroundStyle(selected ? Color.white : Color(white: hovered ? 0.85 : 0.62))
                    .frame(width: tabWidth, height: NotchViewModel.tabRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .onHover { inside in
                    if inside { model.hoveredTab = tab } else if model.hoveredTab == tab { model.hoveredTab = nil }
                }
                .overlay(alignment: .top) {
                    if hovered, !showNames {
                        TabNameTag(title: tab.title)
                            .offset(y: 38)
                            .transition(.opacity)
                    }
                }
                .zIndex(hovered ? 1 : 0)
            }
        }
        .animation(.easeOut(duration: 0.12), value: model.hoveredTab)
        .frame(maxWidth: .infinity)
    }
}

private struct StatusCluster: View {
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void
    @ObservedObject private var timer: TimerService
    @ObservedObject private var buddy: BuddyController
    @ObservedObject private var battery: BatteryMonitor
    @ObservedObject private var caffeinate: CaffeinateService

    init(model: NotchViewModel, services: NotchServices, openSettings: @escaping () -> Void) {
        _model = ObservedObject(wrappedValue: model)
        self.services = services
        self.openSettings = openSettings
        _timer = ObservedObject(wrappedValue: services.timer)
        _buddy = ObservedObject(wrappedValue: services.buddy)
        _battery = ObservedObject(wrappedValue: services.battery)
        _caffeinate = ObservedObject(wrappedValue: services.caffeinate)
    }

    var body: some View {
        HStack(spacing: 9) {
            if Prefs.privacyDot, model.micInUse || model.cameraInUse {
                PrivacyDot()
                    .help(model.cameraInUse ? "The camera is on" : "The microphone is on")
            }
            if buddy.phase == .listening {
                Label("Listening", systemImage: "mic.fill").foregroundStyle(ActivityTint.privacy.color())
            } else if buddy.isReadingWindow {
                Label("Reading window", systemImage: "macwindow").foregroundStyle(ActivityTint.privacy.color())
            } else if buddy.isCapturingScreen {
                Label("Seeing screen", systemImage: "camera.viewfinder").foregroundStyle(ActivityTint.privacy.color())
            }
            if timer.isRunning, model.tab != .timer {
                Label("\(timer.displayText) left", systemImage: "timer")
                    .help("Timer, \(timer.displayText) left")
            }
            if caffeinate.isActive {
                Button { withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.85)) { model.tab = .controls } } label: {
                    Label("Awake", systemImage: "mug")
                }
                .buttonStyle(.plain)
                .help("Keeping your Mac awake. Click for Keep Awake.")
            }
            // macOS already shows the battery in the menu bar; here it only appears when it's low.
            if battery.state.hasBattery, battery.state.percent <= 20, !(battery.state.isCharging || battery.state.isPluggedIn) {
                BatteryGlyph(state: battery.state)
                    .help(battery.state.summary)
            }
            Button(action: { model.isPinned.toggle() }) {
                Image(systemName: "pin.fill")
                    .rotationEffect(.degrees(model.isPinned ? 0 : 45))
                    .foregroundStyle(model.isPinned ? Color.white : Color(white: 0.55))
            }
            .buttonStyle(.plain)
            .help(model.isPinned ? "Unpin panel" : "Keep panel open")
            .accessibilityLabel(model.isPinned ? "Unpin panel" : "Keep panel open")
            Button(action: openSettings) {
                Image(systemName: "gearshape.fill")
                    .foregroundStyle(Color(white: 0.55))
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel("Settings")
            .contextMenu {
                Button("Settings…", action: openSettings)
                Divider()
                Button("Quit GoldenNotch") { NSApp.terminate(nil) }
            }
            Button(action: { NSApp.terminate(nil) }) {
                Image(systemName: "power")
                    .foregroundStyle(Color(white: 0.55))
            }
            .buttonStyle(.plain)
            .help("Quit GoldenNotch (Command-Q)")
            .accessibilityLabel("Quit GoldenNotch")
        }
        .font(.system(size: 11, weight: .regular).monospacedDigit())
        .foregroundStyle(Color(white: 0.55))
        .labelStyle(.titleAndIcon)
    }
}

/// A small battery icon with the percent, green while charging.
struct BatteryGlyph: View {
    let state: BatteryMonitor.State

    var body: some View {
        HStack(spacing: 4) {
            Text("\(state.percent)%")
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(Color.white.opacity(0.55), lineWidth: 1)
                    .frame(width: 21, height: 10)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(fill)
                    .frame(width: max(2, 17 * CGFloat(state.percent) / 100), height: 6)
                    .padding(.leading, 2)
                if state.isCharging || state.isPluggedIn {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 7, weight: .black))
                        .foregroundStyle(Color.white)
                        .frame(width: 21)
                }
            }
        }
    }

    private var fill: Color {
        if state.isCharging || state.isPluggedIn { return ActivityTint.green.color() }
        if state.percent <= 10 { return ActivityTint.red.color() }
        if state.percent <= 20 { return ActivityTint.orange.color() }
        return Color.white.opacity(0.9)
    }
}

/// A Claude-style starburst, drawn in code: uneven rounded rays around the center, in Claude's coral.
struct ClaudeMark: Shape {
    static let symbolName = "claude"
    static let color = Color(red: 0.851, green: 0.467, blue: 0.341)
    /// Each ray's length as a share of the radius, going around once.
    private static let lengths: [CGFloat] = [1.0, 0.82, 0.95, 0.78, 1.0, 0.86, 0.93, 0.8, 0.98, 0.84, 0.9, 0.79]

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let width = radius * 0.24
        var path = Path()
        for (index, length) in Self.lengths.enumerated() {
            let angle = CGFloat(index) / CGFloat(Self.lengths.count) * .pi * 2 - .pi / 2
            let ray = CGRect(x: -width / 2, y: radius * 0.08, width: width, height: radius * length * 0.92)
            let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle - .pi / 2)
            path.addPath(Path(roundedRect: ray, cornerRadius: width / 2), transform: transform)
        }
        path.addEllipse(in: CGRect(x: center.x - radius * 0.2, y: center.y - radius * 0.2, width: radius * 0.4, height: radius * 0.4))
        return path
    }
}
