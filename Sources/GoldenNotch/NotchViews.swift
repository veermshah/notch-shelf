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
        // On a display without a notch the closed state is a small floating pill instead of a fake notch.
        let shape = (model.hasNotch || model.isExpanded)
            ? AnyShape(NotchShape(topRadius: model.earRadius, bottomRadius: model.bottomRadius))
            : AnyShape(RoundedRectangle(cornerRadius: model.pillRadius, style: .continuous))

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
        .animation(Motion.spring(response: 0.38, dampingFraction: 0.86), value: model.isExpanded ? size.height : 0)
        .clipShape(shape)
        .overlay(
            shape.stroke(Color.white.opacity(model.isDropTargeted ? 0.35 : 0), lineWidth: 1.5)
        )
        // Its shadow would put out the light behind it.
        .shadow(color: .black.opacity(model.isExpanded ? (model.isGlowing ? 0.12 : 0.55) : 0), radius: 16, y: 8)
        .animation(.easeInOut(duration: 0.3), value: model.isGlowing)
        .contentShape(Rectangle())
        .onTapGesture {
            // With hover-to-open turned off, a click opens it. A click on your Claude usage opens Usage.
            if !model.isExpanded {
                if model.activity?.kind == .claude, model.tabs.contains(.usage) { model.tab = .usage }
                model.requestExpand?()
            }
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
                .padding(.horizontal, activity.kind == .agents ? Self.edge : 20)
                .frame(height: 30)
            } else {
                HStack(spacing: 0) {
                    leading(tint: tint)
                        .padding(.leading, activity.kind == .agents && activity.detail != nil ? Self.edge : Self.inset)
                        .frame(width: side, alignment: .leading)
                    if model.hasNotch { Spacer(minLength: 0) }
                    trailing(tint: tint)
                        .padding(.trailing, activity.kind == .agents && activity.detail != nil ? Self.edge : Self.inset)
                        .frame(width: side, alignment: .trailing)
                }
                .frame(height: rowHeight)

                if activity.detail != nil {
                    bannerText
                        .padding(.horizontal, activity.kind == .agents ? Self.edge : 18)
                        // Claude's questions read from the left, like the command under them.
                        .frame(maxWidth: .infinity, alignment: activity.kind == .agents ? .leading : .center)
                        .frame(height: activity.kind == .agents ? 28 : 26)
                        .transition(Motion.reduced ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
            }
            if let code = activity.code {
                // The command itself. A chain or a long one shows its first part and how much more,
                // so nothing hidden can be approved from the keyboard.
                HStack(spacing: 8) {
                    Text(CommandLook.styled(code, size: 11.5, inOneLine: true))
                        .lineLimit(1)
                        // A command that may be allowed from the keyboard has to be seen whole.
                        .minimumScaleFactor(0.74)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if let more = activity.codeMore {
                        Text(more)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.95))
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 27)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.075)))
                .padding(.horizontal, Self.edge)
                .padding(.top, 7)
                if let hint = activity.keyHint {
                    HStack(spacing: 16) {
                        ForEach(KeyCaps.pairs(hint), id: \.keys) { pair in
                            HStack(spacing: 6) {
                                KeyCaps(keys: pair.keys)
                                Text(pair.does).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Self.edge)
                    .frame(height: 16)
                    .padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var bannerText: some View {
        (Text(activity.detail ?? "")
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(Color.white.opacity(0.95))
         + Text(activity.subtitle.map { (activity.kind == .agents ? "  " : "  ·  ") + $0 } ?? "")
            .font(.system(size: 12))
            .foregroundColor(Color.white.opacity(0.6)))
            .lineLimit(1)
            // A line of a song reads better a little smaller than cut off.
            .minimumScaleFactor(activity.kind == .music ? 0.72 : 1)
            .truncationMode(.tail)
    }

    /// Space between the content and the outer edge of each wing, the same on both sides.
    static let inset: CGFloat = 14
    /// Everything in one of Claude's questions starts and ends here.
    private static let edge: CGFloat = 16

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
        } else if activity.symbol == BuddyLight.symbolName {
            BuddyLight(size: 18, mood: activity.tint == .gold ? .still : .thinking)
                .frame(width: 20, height: 20)
        } else if activity.symbol == ClaudeMark.symbolName, activity.kind != .claude {
            ClaudeMark().fill(ClaudeMark.color)
                .frame(width: 15, height: 15)
                .frame(width: 20, height: 20, alignment: activity.detail == nil ? .center : .leading)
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
        } else if activity.detail != nil, activity.tint != .needsYou, activity.tint != .gold, activity.kind != .meeting, activity.kind != .events {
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
            if symbol == ClaudeMark.symbolName {
                ClaudeMark().fill(ClaudeMark.color)
                    .frame(width: 10.5, height: 10.5)
                    .scaleEffect(pulse ? 1.1 : 1)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(tint)
                    .scaleEffect(pulse ? 1.12 : 1)
            }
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

    // The bars move in Core Animation, which runs in the window server: the app itself does no work
    // per frame. (Redrawing them in SwiftUI kept a core busy for as long as music played.)
    private var animated: some View {
        BarsLayerView(color: NSColor(color), barCount: barCount, maxHeight: maxHeight)
            .frame(width: CGFloat(barCount) * 2.5 + CGFloat(barCount - 1) * 2, height: maxHeight + 2)
    }
}

private struct BarsLayerView: NSViewRepresentable {
    let color: NSColor
    let barCount: Int
    let maxHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let root = view.layer else { return }
        if root.sublayers?.count != barCount {
            root.sublayers?.forEach { $0.removeFromSuperlayer() }
            for index in 0..<barCount {
                let bar = CALayer()
                bar.cornerRadius = 1.25
                bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                bar.bounds = CGRect(x: 0, y: 0, width: 2.5, height: maxHeight)
                bar.position = CGPoint(x: 1.25 + CGFloat(index) * 4.5, y: (maxHeight + 2) / 2)
                let grow = CABasicAnimation(keyPath: "transform.scale.y")
                grow.fromValue = 0.25
                grow.toValue = 1
                // Different speeds and starting points, so the bars never move in step.
                grow.duration = [0.46, 0.62, 0.38, 0.54][index % 4]
                grow.timeOffset = [0.1, 0.4, 0.2, 0.3][index % 4]
                grow.autoreverses = true
                grow.repeatCount = .infinity
                grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                grow.isRemovedOnCompletion = false
                bar.add(grow, forKey: "grow")
                root.addSublayer(bar)
            }
        }
        root.sublayers?.forEach { $0.backgroundColor = color.cgColor }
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

            ZStack(alignment: .topLeading) {
                if model.showingSections {
                    SectionsGallery(model: model, pick: show)
                        .transition(Motion.reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    content
                        .id(model.tab)
                        .transition(.asymmetric(
                            insertion: Motion.reduced ? .opacity : .opacity.combined(with: .offset(y: 6)),
                            removal: .opacity
                        ))
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, NotchViewModel.contentTopGap + 4)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(Color.white)
        .overlay(alignment: .bottom) {
            // The closed notch would show this; with the panel open there is no closed notch.
            if let level = model.activity, level.level != nil, level.kind == .volume || level.kind == .brightness {
                LevelPill(activity: level)
                    .padding(.bottom, 14)
                    .transition(Motion.reduced ? .opacity : .opacity.combined(with: .offset(y: 10)))
            }
        }
        .onChange(of: model.isExpanded) { open in if !open { model.showingSections = false } }
        .onChange(of: model.tab) { _ in model.showingSections = false }
        .onAppear { swipes.start(model: model) }
        .onDisappear { swipes.stop() }
    }

    @StateObject private var swipes = SectionSwipes()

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
            AgentsTab(agents: services.agents, openSettings: openSettings, fit: { model.fit?(.agents, $0) })
        case .mirror:
            MirrorTab()
        case .buddy:
            BuddyTab(buddy: services.buddy, model: model, openSettings: openSettings)
        case .usage:
            UsageTab(claude: ClaudeUsage.shared, codex: CodexUsage.shared)
        }
    }

    private func show(_ tab: NotchTab) {
        withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.85)) {
            model.tab = tab
            model.showingSections = false
        }
    }
}

/// The volume or brightness, over the bottom of the open panel.
struct LevelPill: View {
    let activity: NotchActivity

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: activity.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(activity.tint.color())
                .frame(width: 20)
            LevelMeter(level: activity.level ?? 0, tint: activity.tint.color())
                .frame(width: 150, height: 6)
            Text("\(Int(((activity.level ?? 0) * 100).rounded()))")
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .frame(width: 26, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(Capsule().fill(Color(white: 0.16)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
        .allowsHitTesting(false)
    }
}

/// The name of the open tab to the left of the notch, status and settings to the right.
struct TopBar: View {
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void
    /// How wide the status icons on the right are right now (the timer and Awake labels come and go).
    @State private var statusWidth: CGFloat = 150

    var body: some View {
        let free: CGFloat = model.expandedSize.width - model.earRadius * 2 - model.notchSize.width
        let side: CGFloat = max(free / 2, 0)
        HStack(spacing: 0) {
            // One button opens every section as a grid; Search sits beside it (Control-Option-K).
            // Then the sections in your order, one click away: as many as fit left of the notch, and
            // more to its right, before the status icons. The rest are in the grid.
            let room = side - (model.showingSections ? 40 : 0)
            let fit = TopBar.fit(model.pages, side: room, statusWidth: statusWidth, current: model.tab)
            let split = TopBar.quickSplit(model.pages, side: room, statusWidth: statusWidth, current: model.tab, width: fit.width, gap: fit.gap)
            let quick = split.left
            HStack(spacing: fit.gap) {
                SectionsButton(model: model, showsName: quick.isEmpty)
                if model.tabs.contains(.search) {
                    Button {
                        withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.82)) { model.tab = .search }
                        model.searchFocusRequest += 1
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(model.tab == .search ? Color.white : Color(white: 0.7))
                            .frame(width: fit.width, height: 26)
                            .background(Capsule().fill(Color.white.opacity(model.tab == .search ? 0.16 : 0.08)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Search apps, files, commands and every part of GoldenNotch (Control-Option-K)")
                    .accessibilityLabel("Search")
                }
                ForEach(quick) { tab in QuickSectionButton(model: model, tab: tab, width: fit.width) }
            }
            .padding(.leading, TopBar.edge)
            .frame(width: side, alignment: .leading)

            Spacer(minLength: 0)

            HStack(spacing: fit.gap) {
                ForEach(split.right) { tab in QuickSectionButton(model: model, tab: tab, width: fit.width) }
                Spacer(minLength: 0)
                StatusCluster(model: model, services: services, openSettings: openSettings)
                    .fixedSize()
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: StatusWidthKey.self, value: proxy.size.width)
                    })
            }
            .padding(.leading, TopBar.notchAir)
            .padding(.trailing, TopBar.edge)
            .frame(width: side, alignment: .trailing)
            .onPreferenceChange(StatusWidthKey.self) { width in
                if abs(width - statusWidth) > 1 { statusWidth = width }
            }
        }
    }
}

extension TopBar {
    // Tight enough that every everyday section, System and Controls included, gets an icon on a
    // standard panel; the glyphs themselves stay the same size.
    static let quickWidth: CGFloat = 28
    static let quickGap: CGFloat = 3
    /// Space between the panel's edge and the first or last icon.
    static let edge: CGFloat = 10

    /// The sections that get their own icon: as many of the first ones as fit in `side`, the width
    /// between the panel's edge and the notch, after the grid and search buttons.
    /// The open section always has an icon: when it isn't one of the first, it takes the last place.
    static func quickSections(_ pages: [NotchTab], side: CGFloat, current: NotchTab? = nil, width: CGFloat = quickWidth, gap: CGFloat = quickGap) -> [NotchTab] {
        // Edge padding, the grid button, the search button and a little air before the notch.
        let room = side - edge - 34 - gap - width - gap - 4
        let count = max(0, Int((room + gap) / (width + gap)))
        guard count > 1 else { return [] }
        var quick = Array(pages.prefix(count))
        if let current, pages.contains(current), !quick.contains(current) { quick[quick.count - 1] = current }
        return quick
    }
}

extension TopBar {
    /// Air between the notch and the first icon on either side.
    static let notchAir: CGFloat = 6

    /// How many section icons fit right of the notch, in front of status icons `statusWidth` wide.
    static func rightCount(side: CGFloat, statusWidth: CGFloat, width: CGFloat = quickWidth, gap: CGFloat = quickGap) -> Int {
        let room = side - notchAir - edge - statusWidth - 6
        return max(0, Int((room + gap) / (width + gap)))
    }

    /// The icon width and gap to use: the roomiest that still gives Controls and System an icon,
    /// down to a floor where icons would get hard to hit. Wide status icons (a running timer, Awake)
    /// squeeze the icons instead of pushing those two into the grid.
    static func fit(_ pages: [NotchTab], side: CGFloat, statusWidth: CGFloat, current: NotchTab? = nil) -> (width: CGFloat, gap: CGFloat) {
        var wanted = (pages.lastIndex { $0 == .controls || $0 == .system } ?? -1) + 1
        // A later section that is open takes a place of its own, not System's.
        if let current, let index = pages.firstIndex(of: current), index >= wanted { wanted += 1 }
        var width = quickWidth
        while true {
            let gap: CGFloat = width >= 26 ? quickGap : (width >= 22 ? 2 : 1)
            let left = quickSections(pages, side: side, width: width, gap: gap).count
            let total = left == 0 ? 0 : left + rightCount(side: side, statusWidth: statusWidth, width: width, gap: gap)
            if total >= wanted || width <= 20 { return (width, gap) }
            width -= 1
        }
    }

    /// The section icons for each side of the notch, in your order. The open section always has one.
    static func quickSplit(_ pages: [NotchTab], side: CGFloat, statusWidth: CGFloat, current: NotchTab? = nil, width: CGFloat = quickWidth, gap: CGFloat = quickGap) -> (left: [NotchTab], right: [NotchTab]) {
        let left = quickSections(pages, side: side, width: width, gap: gap)
        guard !left.isEmpty else { return ([], []) }
        var all = Array(pages.prefix(left.count + rightCount(side: side, statusWidth: statusWidth, width: width, gap: gap)))
        if let current, pages.contains(current), !all.contains(current) { all[all.count - 1] = current }
        return (Array(all.prefix(left.count)), Array(all.dropFirst(left.count)))
    }
}

private struct StatusWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 150
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// An icon in the top bar that jumps straight to one of the first sections.
struct QuickSectionButton: View {
    @ObservedObject var model: NotchViewModel
    let tab: NotchTab
    var width: CGFloat = TopBar.quickWidth
    @State private var hovering = false

    var body: some View {
        let current = model.tab == tab && !model.showingSections
        Button {
            withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.85)) {
                model.tab = tab
                model.showingSections = false
            }
        } label: {
            Image(systemName: tab.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.white.opacity(current ? 1 : (hovering ? 0.95 : 0.6)))
                .frame(width: width, height: 26)
                .background(Capsule().fill(Color.white.opacity(current ? 0.16 : (hovering ? 0.09 : 0))))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tab.title)
        .accessibilityLabel(tab.title)
    }
}

/// The open section's name; a click swaps the section for a grid of all of them.
struct SectionsButton: View {
    @ObservedObject var model: NotchViewModel
    /// False when the open section is already lit among the quick icons.
    var showsName = true
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(Motion.spring(response: 0.32, dampingFraction: 0.86)) { model.showingSections.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.showingSections ? "chevron.left" : "square.grid.2x2.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(width: 14)
                // The name only when the open section has no icon of its own in the bar.
                if model.showingSections || showsName {
                    Text(model.showingSections ? "Back" : model.tab.shortTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(Color.white.opacity(hovering || model.showingSections ? 1 : 0.85))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(model.showingSections ? 0.18 : (hovering ? 0.13 : 0.08))))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(model.showingSections ? "Back to \(model.tab.title)" : "Show every section. Swipe sideways up here to move between them.")
        .accessibilityLabel(model.showingSections ? "Back" : "All sections")
    }
}

/// Every section as a large tile with its name, shown in place of the open section.
struct SectionsGallery: View {
    @ObservedObject var model: NotchViewModel
    var pick: (NotchTab) -> Void
    @State private var hovered: NotchTab?

    var body: some View {
        let pages = model.pages
        let columns = SectionsGallery.columns(for: pages.count)
        let rows = stride(from: 0, to: pages.count, by: columns).map { Array(pages[$0..<min($0 + columns, pages.count)]) }
        VStack(spacing: 8) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(rows[row]) { tab in tile(tab) }
                    // A short last row keeps its tiles the same width as the rows above.
                    ForEach(0..<(columns - rows[row].count), id: \.self) { _ in Color.clear }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Two rows whenever there are enough sections to need them.
    static func columns(for count: Int) -> Int {
        count <= 5 ? max(count, 1) : (count + 1) / 2
    }

    private func tile(_ tab: NotchTab) -> some View {
        let current = model.tab == tab
        let lit = hovered == tab
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button { pick(tab) } label: {
            VStack(spacing: 7) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 21, weight: .medium))
                    .frame(height: 24)
                Text(tab.shortTitle)
                    .font(.system(size: 12, weight: current ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Color.white.opacity(current || lit ? 1 : 0.8))
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(Color.white.opacity(lit ? 0.14 : (current ? 0.10 : 0.05))))
            .overlay(shape.strokeBorder(Color.white.opacity(current ? 0.45 : (lit ? 0.2 : 0.05)), lineWidth: 1))
            .scaleEffect(lit && !Motion.reduced ? 1.025 : 1)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) {
                if inside { hovered = tab } else if hovered == tab { hovered = nil }
            }
        }
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

/// A two-finger sideways swipe anywhere on the open panel moves to the next or previous section.
/// A row that itself scrolls sideways (screenshots, shelf files) keeps the swipe while the pointer is on it.
final class SectionSwipes: ObservableObject {
    private var monitor: Any?
    private var travelled: CGFloat = 0
    private var fired = false
    static let threshold: CGFloat = 36

    private var edgeMonitor: Any?

    func start(model: NotchViewModel) {
        guard monitor == nil, !SnapshotMode.isActive else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak model] event in
            guard let self, let model, model.isExpanded, let window = event.window, window is NotchPanel else { return event }
            return self.handle(event, model: model, window: window) ? nil : event
        }
        // With the pointer pushed against the very top of the screen, macOS hands the swipe to the
        // menu bar instead of the panel. Those arrive here; they can be watched but not taken.
        edgeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self, weak model] event in
            guard let self, let model, model.isExpanded,
                  let panel = NSApp.windows.first(where: { $0 is NotchPanel && $0.isVisible }) else { return }
            let pointer = NSEvent.mouseLocation
            let frame = panel.frame
            guard pointer.x >= frame.minX, pointer.x <= frame.maxX, pointer.y >= frame.maxY - model.topInset - 6 else { return }
            _ = self.handle(event, model: model, window: nil)
        }
    }

    /// True when the swipe was used (or is being followed) and nothing else should scroll with it.
    private func handle(_ event: NSEvent, model: NotchViewModel, window: NSWindow?) -> Bool {
        guard event.momentumPhase.isEmpty else { return false }
        if event.phase.contains(.began) {
            travelled = 0
            fired = false
            // Decided once, where the swipe starts, so it can't change hands halfway through.
            yields = window.map { Self.sidewaysScroller(under: event, in: $0) } ?? false
        }
        guard !yields else { return false }
        guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return followUpward(event, over: window) }
        travelled += event.scrollingDeltaX
        if let direction = Self.direction(travelled: travelled, alreadyFired: fired) {
            fired = true
            withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.85)) {
                if model.showingSections { model.showingSections = false } else { model.step(direction) }
            }
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) { travelled = 0; fired = false }
        return true
    }

    private var yields = false
    private var lifted: CGFloat = 0

    /// Pushing the panel back up into the notch closes it, unless the pointer is on something that scrolls.
    private func followUpward(_ event: NSEvent, over window: NSWindow?) -> Bool {
        if event.phase.contains(.began) { lifted = 0 }
        // Without a window the pointer is against the top of the screen, where nothing scrolls.
        let scrolls = window.map { Self.scroller(under: event, in: $0) { document, visible in document.height > visible.height + 1 } } ?? false
        guard Prefs.notchGestures, event.hasPreciseScrollingDeltas, !scrolls else { return false }
        lifted += event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? 1 : -1)
        guard lifted < -Self.liftToClose, !fired else { return false }
        fired = true
        lifted = 0
        NotificationCenter.default.post(name: .notchDismiss, object: nil)
        return true
    }

    /// Further than a sideways swipe, because closing by accident is more annoying than swiping again.
    static let liftToClose: CGFloat = 70

    /// True when the pointer is over something that has more to show sideways.
    private static func sidewaysScroller(under event: NSEvent, in window: NSWindow) -> Bool {
        scroller(under: event, in: window) { document, visible in document.width > visible.width + 1 }
    }

    private static func scroller(under event: NSEvent, in window: NSWindow, where moves: (CGSize, CGSize) -> Bool) -> Bool {
        guard let content = window.contentView else { return false }
        let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        var view = content.hitTest(point)
        while let current = view {
            if let scroll = current as? NSScrollView, let document = scroll.documentView,
               moves(document.frame.size, scroll.contentSize) {
                return true
            }
            view = current.superview
        }
        return false
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let edgeMonitor { NSEvent.removeMonitor(edgeMonitor) }
        edgeMonitor = nil
    }

    /// One step per swipe: fingers moving left (negative travel) go to the next section.
    static func direction(travelled: CGFloat, alreadyFired: Bool) -> Int? {
        guard !alreadyFired, abs(travelled) >= threshold else { return nil }
        return travelled < 0 ? 1 : -1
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
        HStack(spacing: 4) {
            if Prefs.privacyDot, model.micInUse || model.cameraInUse {
                PrivacyDot()
                    .help(model.cameraInUse ? "The camera is on" : "The microphone is on")
            }
            if buddy.phase == .listening {
                Label("Listening", systemImage: "mic.fill").foregroundStyle(Theme.gold)
            } else if buddy.isReadingWindow {
                Label("Reading window", systemImage: "macwindow").foregroundStyle(ActivityTint.privacy.color())
            } else if buddy.isCapturingScreen {
                Label("Seeing screen", systemImage: "camera.viewfinder").foregroundStyle(ActivityTint.privacy.color())
            }
            if timer.isRunning, model.tab != .timer {
                Label("\(timer.displayText) left", systemImage: "timer")
                    .help("Timer, \(timer.displayText) left")
            }
            Button { ScreenshotTaker.take(.area) } label: {
                Image(systemName: "camera.viewfinder").foregroundStyle(Color(white: 0.6)).barIcon()
            }
            .buttonStyle(.plain)
            .help("Take a screenshot of an area")
            .accessibilityLabel("Take a screenshot")
            .contextMenu {
                Button("Area to Clipboard") { ScreenshotTaker.take(.areaToClipboard) }
                Button("A Window") { ScreenshotTaker.take(.window) }
                Button("Recording and More Options…") { ScreenshotTaker.take(.options) }
            }
            Button { caffeinate.toggle() } label: {
                if caffeinate.isActive {
                    Label("Awake", systemImage: "mug.fill").font(.system(size: 12, weight: .medium)).frame(height: 26).contentShape(Rectangle())
                } else {
                    Image(systemName: "mug").foregroundStyle(Color(white: 0.6)).barIcon()
                }
            }
            .buttonStyle(.plain)
            .help(caffeinate.isActive ? "Keeping your Mac awake. Click to stop." : "Keep the Mac awake")
            .accessibilityLabel(caffeinate.isActive ? "Stop keeping the Mac awake" : "Keep the Mac awake")
            // macOS already shows the battery in the menu bar; here it only appears when it's low.
            if battery.state.hasBattery, battery.state.percent <= 20, !(battery.state.isCharging || battery.state.isPluggedIn) {
                BatteryGlyph(state: battery.state)
                    .help(battery.state.summary)
            }
            Button(action: { model.isPinned.toggle() }) {
                Image(systemName: "pin.fill")
                    .rotationEffect(.degrees(model.isPinned ? 0 : 45))
                    .foregroundStyle(model.isPinned ? Color.white : Color(white: 0.6))
                    .barIcon()
            }
            .buttonStyle(.plain)
            .help(model.isPinned ? "Unpin panel" : "Keep panel open")
            .accessibilityLabel(model.isPinned ? "Unpin panel" : "Keep panel open")
            Button(action: openSettings) {
                Image(systemName: "gearshape.fill")
                    .foregroundStyle(Color(white: 0.6))
                    .barIcon()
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
                    .foregroundStyle(Color(white: 0.6))
                    .barIcon()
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
extension View {
    /// A top bar icon big enough to hit without aiming: the whole 28 by 26 point box takes the click.
    func barIcon() -> some View {
        font(.system(size: 14, weight: .regular))
            .frame(width: 28, height: 26)
            .contentShape(Rectangle())
    }
}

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
