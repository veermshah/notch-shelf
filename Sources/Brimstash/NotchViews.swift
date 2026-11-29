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
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(
            shape.stroke(Color.white.opacity(model.isDropTargeted ? 0.35 : 0), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(model.isExpanded ? 0.55 : 0), radius: 16, y: 8)
        .contentShape(Rectangle())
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

            if let detail = activity.detail {
                (Text(detail)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.95))
                 + Text(activity.subtitle.map { "  ·  \($0)" } ?? "")
                    .font(.system(size: 12))
                    .foregroundColor(Color.white.opacity(0.6)))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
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
        } else {
            Image(systemName: activity.symbol)
                .font(.system(size: 14, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(tint, tint)
                .frame(width: 20, height: 20)
        }
    }

    @ViewBuilder
    private func trailing(tint: Color) -> some View {
        if let level = activity.level {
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
        } else if activity.detail != nil {
            // With a banner below, the banner is the news; the wing text is just a quiet label.
            Text(activity.text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.6))
                .lineLimit(1)
                .fixedSize()
        } else {
            Text(activity.text)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(tint == .white ? Color.white.opacity(0.92) : tint)
                .lineLimit(1)
                .contentTransition(.numericText())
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
                .frame(height: model.topInset)

            ZStack(alignment: .topLeading) {
                content
                    .id(model.tab)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 6)),
                        removal: .opacity
                    ))
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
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
        case .music:
            MusicTab(nowPlaying: services.nowPlaying, audio: services.audio)
        case .shelf:
            ShelfTab(shelf: services.shelf, isDropTargeted: model.isDropTargeted)
        case .calendar:
            CalendarTab(calendar: services.calendar)
        case .notes:
            NotesTab(notes: services.notes, model: model, prompter: services.prompter)
        case .clipboard:
            ClipboardTab(clipboard: services.clipboard, model: model)
        case .timer:
            TimerTab(timer: services.timer, eyeBreak: services.eyeBreak)
        case .controls:
            ControlsTab(services: services)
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

/// Tabs to the left of the notch, status and settings to the right.
struct TopBar: View {
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void
    @Namespace private var tabSpace

    var body: some View {
        let free: CGFloat = model.expandedSize.width - model.earRadius * 2 - model.notchSize.width
        let side: CGFloat = max(free / 2, 0)
        // Tabs share the space left of the camera; they shrink a little when there are many of them.
        let count = CGFloat(max(model.tabs.count, 1))
        let share: CGFloat = (side - 26) / count
        let tabWidth: CGFloat = min(26, max(19, share))
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(model.tabs) { tab in
                    Button {
                        withAnimation(Motion.spring(response: 0.35, dampingFraction: 0.82)) { model.tab = tab }
                    } label: {
                        Image(systemName: tab.symbol)
                            .symbolVariant(model.tab == tab ? .fill : .none)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: tabWidth, height: 24)
                            .background {
                                if model.tab == tab {
                                    Capsule()
                                        .fill(Color.white.opacity(0.16))
                                        .matchedGeometryEffect(id: "tab", in: tabSpace)
                                }
                            }
                            .foregroundStyle(model.tab == tab ? Color.white : Color(white: 0.55))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tab.title)
                }
            }
            .padding(.leading, 14)
            .frame(width: side, alignment: .leading)

            Spacer(minLength: 0)

            StatusCluster(model: model, services: services, openSettings: openSettings)
                .padding(.trailing, 16)
                .frame(width: side, alignment: .trailing)
        }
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
        HStack(spacing: 10) {
            if buddy.phase == .listening {
                Label("Listening", systemImage: "mic.fill").foregroundStyle(ActivityTint.red.color())
            } else if buddy.isCapturingScreen {
                Label("Seeing screen", systemImage: "camera.viewfinder").foregroundStyle(ActivityTint.red.color())
            }
            if timer.isRunning {
                Label(timer.displayText, systemImage: "timer")
            }
            if caffeinate.isActive {
                Image(systemName: "cup.and.saucer.fill")
                    .help("Keeping your Mac awake")
            }
            if battery.state.hasBattery {
                BatteryGlyph(state: battery.state)
                    .help(battery.state.summary)
            }
            Button(action: { model.isPinned.toggle() }) {
                Image(systemName: "pin.fill")
                    .rotationEffect(.degrees(model.isPinned ? 0 : 45))
                    .foregroundStyle(model.isPinned ? ActivityTint.orange.color() : Color(white: 0.55))
            }
            .buttonStyle(.plain)
            .help(model.isPinned ? "Unpin panel" : "Keep panel open")
            Button(action: openSettings) {
                Image(systemName: "gearshape.fill")
                    .foregroundStyle(Color(white: 0.55))
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
        .foregroundStyle(Color.white.opacity(0.7))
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
