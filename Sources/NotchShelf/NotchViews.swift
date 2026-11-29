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
        let radius: CGFloat = model.isExpanded ? 22 : (model.hasNotch ? 10 : 6)

        ZStack(alignment: .top) {
            NotchShape(bottomRadius: radius)
                .fill(Color.black)

            if model.isExpanded {
                ExpandedView(model: model, services: services, openSettings: openSettings)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if let activity = model.activity {
                CollapsedActivityView(
                    activity: activity,
                    sideWidth: model.collapsedSideWidth,
                    hasNotch: model.hasNotch
                )
                .frame(height: size.height)
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(NotchShape(bottomRadius: radius))
        .contentShape(Rectangle())
        .onDrop(of: [UTType.fileURL], isTargeted: $model.isDropTargeted) { providers in
            services.shelf.add(providers: providers)
            return true
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

/// Flat top, rounded bottom corners, like the notch itself.
struct NotchShape: Shape {
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let r = min(bottomRadius, rect.height / 2, rect.width / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: Collapsed live activity

/// Icon on the left of the notch, text or a little equalizer on the right.
/// The middle sits behind the camera housing, so nothing is drawn there.
struct CollapsedActivityView: View {
    let activity: NotchActivity
    let sideWidth: CGFloat
    let hasNotch: Bool

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: activity.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(activity.tint.color)
                .frame(width: sideWidth)
            if hasNotch { Spacer(minLength: 0) }
            Group {
                if activity.showsBars {
                    EqualizerBars(color: activity.tint.color)
                } else {
                    Text(activity.text)
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.9))
                        .lineLimit(1)
                }
            }
            .frame(width: sideWidth)
        }
    }
}

struct EqualizerBars: View {
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.18)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: 4 + 8 * abs(sin(t * 3.1 + Double(index) * 1.3)))
                }
            }
            .animation(.easeInOut(duration: 0.18), value: t)
        }
        .frame(height: 14)
    }
}

// MARK: Expanded panel

struct ExpandedView: View {
    @ObservedObject var model: NotchViewModel
    let services: NotchServices
    var openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TopBar(model: model, timer: services.timer, buddy: services.buddy, openSettings: openSettings)
                .frame(height: model.topInset)

            Group {
                switch model.tab {
                case .home:
                    HomeTab(services: services, isDropTargeted: model.isDropTargeted, openSettings: openSettings)
                case .media:
                    MediaTab(nowPlaying: services.nowPlaying, calendar: services.calendar)
                case .clipboard:
                    ClipboardTab(clipboard: services.clipboard)
                case .timer:
                    TimerTab(timer: services.timer)
                case .mirror:
                    MirrorTab()
                case .buddy:
                    BuddyTab(buddy: services.buddy, model: model, openSettings: openSettings)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(Color.white)
    }
}

/// Tabs to the left of the notch, status and settings to the right.
struct TopBar: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var timer: TimerService
    @ObservedObject var buddy: BuddyController
    var openSettings: () -> Void

    var body: some View {
        let side = max((model.expandedSize.width - model.notchSize.width) / 2, 0)
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(NotchTab.allCases) { tab in
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { model.tab = tab }
                    } label: {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 28, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.white.opacity(model.tab == tab ? 0.18 : 0))
                            )
                            .foregroundStyle(Color.white.opacity(model.tab == tab ? 1 : 0.6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tab.title)
                }
            }
            .padding(.leading, 18)
            .frame(width: side, alignment: .leading)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                if buddy.phase == .listening {
                    Label("Listening", systemImage: "mic.fill").foregroundStyle(Color.red)
                } else if buddy.isCapturingScreen {
                    Label("Seeing screen", systemImage: "camera.viewfinder").foregroundStyle(Color.red)
                }
                if timer.isRunning {
                    Label(timer.displayText, systemImage: "timer").foregroundStyle(Color.orange)
                }
                Button(action: { model.isPinned.toggle() }) {
                    Image(systemName: model.isPinned ? "pin.fill" : "pin")
                }
                .buttonStyle(.plain)
                .help(model.isPinned ? "Unpin panel" : "Keep panel open")
                Button(action: openSettings) {
                    Image(systemName: "gearshape.fill")
                }
                .buttonStyle(.plain)
                .help("Settings")
            }
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.7))
            .padding(.trailing, 18)
            .frame(width: side, alignment: .trailing)
        }
    }
}

// MARK: Shared pieces

struct SectionDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(width: 1)
            .padding(.vertical, 4)
    }
}

struct CardTitle: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Color.white.opacity(0.5))
    }
}

struct PillButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(Color.white.opacity(prominent ? 0.9 : (configuration.isPressed ? 0.25 : 0.14)))
            )
            .foregroundStyle(prominent ? Color.black : Color.white)
    }
}

struct HintText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.7))
            .fixedSize(horizontal: false, vertical: true)
    }
}
