import AppKit
import SwiftUI

/// The first thing you see: what's playing, the weather, and today at a glance.
struct HomeTab: View {
    let services: NotchServices
    var openSettings: () -> Void
    var showTab: (NotchTab) -> Void
    /// Cards turned off in Settings, Layout.
    @AppStorage(Prefs.Extra.hiddenHomeCards) private var hiddenCards = ""

    @ObservedObject private var usage = ClaudeUsage.shared

    private func shows(_ card: HomeCard) -> Bool {
        !hiddenCards.split(separator: ",").contains(Substring(card.rawValue))
    }

    /// Shown once Claude Code's logs are found on this Mac.
    private var showsClaude: Bool { shows(.claude) && (usage.found || usage.limits != nil) }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if shows(.music) {
                MiniPlayerCard(nowPlaying: services.nowPlaying, showTab: showTab)
                    .frame(minWidth: 240, maxWidth: 318)
            }
            if shows(.weather) {
                WeatherCard(weather: services.weather, openSettings: openSettings)
                    .frame(width: 168)
            }
            if shows(.today) || shows(.battery) || showsClaude {
                VStack(spacing: 10) {
                    if shows(.today) {
                        TodayCard(calendar: services.calendar, meeting: services.meeting, showTab: showTab)
                    }
                    if shows(.battery) || showsClaude {
                        HStack(spacing: 10) {
                            if showsClaude {
                                ClaudeUsageCard(usage: usage)
                            }
                            if shows(.battery) {
                                BatteryCard(battery: services.battery, compact: showsClaude)
                                    .frame(maxWidth: showsClaude ? 92 : .infinity)
                            }
                        }
                        .frame(height: shows(.today) ? 56 : nil)
                    }
                }
                .frame(minWidth: 180)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: Mini player

struct MiniPlayerCard: View {
    @ObservedObject var nowPlaying: NowPlayingService
    var showTab: (NotchTab) -> Void
    @AppStorage(Prefs.Key.showMusic) private var showMusic = true

    var body: some View {
        let tint = ActivityTint.accent.color(accent: nowPlaying.accent)
        NotchCard {
            if showMusic, let track = nowPlaying.track {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        ArtworkView(image: nowPlaying.artwork, fallbackIcon: track.player.icon, size: 60, radius: 13, glow: tint)
                            .onTapGesture { showTab(.music) }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(track.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .lineLimit(1)
                                if track.isPlaying {
                                    EqualizerBars(color: tint, barCount: 4, maxHeight: 10)
                                }
                                Spacer(minLength: 4)
                                Image(nsImage: track.player.icon)
                                    .resizable()
                                    .frame(width: 16, height: 16)
                                    .help("Playing in \(track.player.rawValue)")
                            }
                            Text(track.artist)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                        .frame(height: 60)
                    }
                    if let duration = track.duration, duration > 0 {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let elapsed = track.elapsed(at: context.date)
                            VStack(spacing: 2) {
                                Scrubber(elapsed: elapsed, duration: duration, tint: tint) { seconds in
                                    nowPlaying.seek(to: seconds)
                                }
                                HStack {
                                    Text(TimeText.clock(elapsed))
                                    Spacer()
                                    Text("-" + TimeText.clock(max(duration - elapsed, 0)))
                                }
                                .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(Color(white: 0.55))
                            }
                        }
                    }
                    MediaControls(nowPlaying: nowPlaying, isPlaying: track.isPlaying, size: 14)
                        .frame(maxWidth: .infinity)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "Now Playing", symbol: "music.note")
                    Spacer(minLength: 0)
                    HStack(spacing: 12) {
                        ArtworkView(image: nil, fallbackIcon: nil, size: 56, radius: 12, glow: nil)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(showMusic ? "Nothing playing" : "Music is off")
                                .font(.system(size: 13, weight: .semibold))
                            Text(nowPlaying.permissionDenied
                                 ? "Allow Automation for Music or Spotify in System Settings."
                                 : "Play something in Music or Spotify.")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct MediaControls: View {
    @ObservedObject var nowPlaying: NowPlayingService
    let isPlaying: Bool
    var size: CGFloat = 16

    var body: some View {
        HStack(spacing: size * 1.4) {
            Button { nowPlaying.send(.previous) } label: {
                Image(systemName: "backward.fill").font(.system(size: size * 0.85, weight: .semibold))
            }
            .buttonStyle(CircleIconButtonStyle(size: size * 2))
            Button { nowPlaying.send(.playPause) } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 1.15, weight: .bold))
                    .contentTransition(.symbolEffectIfAvailable)
            }
            .buttonStyle(CircleIconButtonStyle(size: size * 2.4, filled: true))
            Button { nowPlaying.send(.next) } label: {
                Image(systemName: "forward.fill").font(.system(size: size * 0.85, weight: .semibold))
            }
            .buttonStyle(CircleIconButtonStyle(size: size * 2))
        }
    }
}

extension ContentTransition {
    /// The SF Symbols swap animation where it exists, a crossfade otherwise.
    static var symbolEffectIfAvailable: ContentTransition {
        if #available(macOS 14.0, *) { return .symbolEffect(.replace) }
        return .opacity
    }
}

// MARK: Weather

struct WeatherCard: View {
    @ObservedObject var weather: WeatherService
    var openSettings: () -> Void

    var body: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 4) {
                if let now = weather.current {
                    HStack(alignment: .top) {
                        Text(now.place)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Image(systemName: WeatherCode.symbol(now.code, isDay: now.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 20))
                    }
                    Text("\(Int(now.temperature.rounded()))°")
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .contentTransition(.numericText())
                        .padding(.top, -6)
                    Spacer(minLength: 0)
                    Text(WeatherCode.description(now.code))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        if let high = now.high { Label("\(Int(high.rounded()))°", systemImage: "arrow.up") }
                        if let low = now.low { Label("\(Int(low.rounded()))°", systemImage: "arrow.down") }
                    }
                    .labelStyle(CompactLabelStyle())
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                } else {
                    CardTitle(text: "Weather", symbol: "cloud.sun.fill")
                    HintText(text: weather.message ?? "Loading the weather")
                    Spacer(minLength: 0)
                    Button("Settings", action: openSettings)
                        .buttonStyle(PillButtonStyle())
                }
            }
        }
    }
}

struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.font(.system(size: 8, weight: .bold))
            configuration.title
        }
    }
}

// MARK: Today

struct TodayCard: View {
    @ObservedObject var calendar: CalendarService
    @ObservedObject var meeting: MeetingService
    var showTab: (NotchTab) -> Void
    @AppStorage(Prefs.Key.calendarEnabled) private var calendarEnabled = false

    var body: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Date().formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.secondary)
                    Text(Date().formatted(.dateTime.day()))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                    Spacer()
                    if calendarEnabled, let call = meeting.upcoming {
                        Text(call.start > Date() ? "\(call.service) in \(max(Int((call.start.timeIntervalSinceNow / 60).rounded(.up)), 1)) min" : "\(call.service) now")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .onTapGesture { showTab(.calendar) }

                if !calendarEnabled {
                    HintText(text: "Turn on Calendar to see what's next.")
                    Button("Turn On") {
                        calendarEnabled = true
                        calendar.enable()
                    }
                    .buttonStyle(PillButtonStyle())
                } else if let call = meeting.upcoming {
                    // Meeting mode: the call that's about to start, with Join and a quick camera check.
                    VStack(alignment: .leading, spacing: 8) {
                        Text(call.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Button("Join") { meeting.join() }
                                .buttonStyle(PillButtonStyle(prominent: true, tint: ActivityTint.blue.color()))
                            Button("Check Camera") { showTab(.mirror) }
                                .buttonStyle(PillButtonStyle())
                        }
                    }
                } else if let next = calendar.events.first {
                    EventRow(event: next)
                    if calendar.events.count > 1 {
                        Text("+\(calendar.events.count - 1) more today")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.tertiary)
                    }
                } else {
                    Text("Nothing else today")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }

                Spacer(minLength: 0)
            }
        }
    }
}

/// Battery on its own small card: a ring in the battery's color, the percent and the time left.
struct BatteryCard: View {
    @ObservedObject var battery: BatteryMonitor
    /// Just the ring, when it shares its row with another card.
    var compact = false

    private var healthLine: String {
        var parts: [String] = []
        if let health = battery.state.healthPercent { parts.append("Health \(health)%") }
        if let cycles = battery.state.cycleCount { parts.append("\(cycles) cycles") }
        return parts.isEmpty ? "Battery" : parts.joined(separator: " · ")
    }

    var body: some View {
        NotchCard(padding: 10) {
            if battery.state.hasBattery {
                HStack(spacing: 10) {
                    BatteryRing(state: battery.state, size: 34, showsPercent: true)
                    if !compact {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(battery.state.summary)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(healthLine)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .help(battery.state.summary)
            } else {
                Label("On power adapter", systemImage: "powerplug.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxHeight: .infinity)
            }
        }
    }
}

struct BatteryRing: View {
    let state: BatteryMonitor.State
    var size: CGFloat = 38
    var showsPercent = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.15), lineWidth: 4)
            Circle()
                .trim(from: 0, to: CGFloat(state.percent) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if showsPercent {
                Text("\(state.percent)")
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded).monospacedDigit())
            } else if state.isCharging || state.isPluggedIn {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.32, weight: .bold))
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
        .animation(Motion.spring(response: 0.5, dampingFraction: 0.8), value: state.percent)
    }

    private var color: Color {
        if state.isCharging || state.isPluggedIn { return ActivityTint.green.color() }
        if state.percent <= 10 { return ActivityTint.red.color() }
        if state.percent <= 20 { return ActivityTint.orange.color() }
        return Color.white.opacity(0.9)
    }
}

struct EventRow: View {
    let event: CalendarService.Event
    /// In the wide agenda the times sit in a right-hand column instead of under the title.
    var timesOnRight = false

    var body: some View {
        if timesOnRight {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(event.color.map { Color(nsColor: $0) } ?? ActivityTint.blue.color())
                    .frame(width: 3, height: 18)
                Text(event.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let url = joinURL {
                    Button("Join") { NSWorkspace.shared.open(url) }
                        .buttonStyle(PillButtonStyle(prominent: true, tint: ActivityTint.blue.color()))
                        .help("\(MeetingService.serviceName(url)), \(timeText)")
                } else {
                    Text(timeText)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(event.isNow ? ActivityTint.green.color() : Theme.secondary)
                }
            }
            .opacity(event.end < Date() && !event.isAllDay ? 0.45 : 1)
        } else {
            stacked
        }
    }

    private var stacked: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(event.color.map { Color(nsColor: $0) } ?? ActivityTint.blue.color())
                .frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 11))
                    .foregroundStyle(event.isNow ? ActivityTint.green.color() : Theme.secondary)
            }
        }
        .opacity(event.end < Date() && !event.isAllDay ? 0.45 : 1)
    }

    /// A video call that's on now or starts within the meeting lead time gets a Join button instead of its time.
    private var joinURL: URL? {
        guard Prefs.meetingMode, let url = event.meetingURL, event.end > Date() else { return nil }
        return event.start.timeIntervalSinceNow <= Prefs.meetingLead * 60 ? url : nil
    }

    private var timeText: String {
        if event.isAllDay { return "All day" }
        if event.isNow { return "Now, until \(TimeText.shortTime(event.end))" }
        return "\(TimeText.shortTime(event.start)) to \(TimeText.shortTime(event.end))"
    }
}

// MARK: Shelf

struct ShelfTab: View {
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var model: NotchViewModel
    var isDropTargeted: Bool
    private var showingRecent: Bool {
        get { model.shelfShowsRecent }
        nonmutating set { model.shelfShowsRecent = newValue }
    }

    var body: some View {
        NotchCard(padding: 12) { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                CardTitle(text: showingRecent ? "Recently Removed" : (shelf.items.isEmpty ? "File Shelf" : "File Shelf · \(shelf.items.count)"), symbol: showingRecent ? "clock.arrow.circlepath" : "tray.full")
                Spacer()
                if showingRecent {
                    if !shelf.recent.isEmpty {
                        Button("Restore All") { withAnimation(Theme.spring) { shelf.restoreAll() } }
                            .buttonStyle(PillButtonStyle())
                        Button("Forget") { shelf.forgetRecent() }
                            .buttonStyle(QuietTextButtonStyle())
                            .help("Clears this list. Your files stay where they are.")
                    }
                } else {
                    if !shelf.selection.isEmpty {
                        Text("\(shelf.selection.count) selected")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                        Button { ShelfQuickLook.shared.show(shelf.selectedItems) } label: {
                            Image(systemName: "eye")
                        }
                        .buttonStyle(PillButtonStyle())
                        .help("Quick Look (Space)")
                        Button { shelf.zip(shelf.selectedItems) } label: {
                            Image(systemName: "doc.zipper")
                        }
                        .buttonStyle(PillButtonStyle())
                        .help("Zip the selected files")
                    }
                    if !shelf.items.isEmpty {
                        Button { shelf.airDropAll() } label: {
                            Label("AirDrop All", systemImage: "dot.radiowaves.left.and.right")
                        }
                        .buttonStyle(PillButtonStyle())
                        .help("Send everything on the shelf with AirDrop")
                        Button("Clear Shelf") { withAnimation(Theme.spring) { shelf.removeAll() } }
                            .buttonStyle(QuietTextButtonStyle())
                            .help("Takes everything off the shelf. Your files stay where they are, and Recently Removed can put them back.")
                    }
                }
                if !shelf.recent.isEmpty || showingRecent {
                    Button { withAnimation(Theme.spring) { showingRecent.toggle() } } label: {
                        Image(systemName: showingRecent ? "tray.full" : "clock.arrow.circlepath")
                    }
                    .buttonStyle(CircleIconButtonStyle(size: 22))
                    .help(showingRecent ? "Back to the shelf" : "Recently removed files")
                }
            }

            if showingRecent {
                recentStrip
            } else {
                shelfStrip
            }
        }
    }

    private var recentStrip: some View {
        Group {
            if shelf.recent.isEmpty {
                HintText(text: "Files you take off the shelf show up here for a while, so you can put them back.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(shelf.recent) { item in
                            RecentTile(item: item) { withAnimation(Theme.spring) { shelf.restore(item) } }
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private var shelfStrip: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(isDropTargeted ? 0.08 : 0))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(isDropTargeted ? 0.55 : (shelf.items.isEmpty ? 0.18 : 0)),
                    style: StrokeStyle(lineWidth: 1.5, dash: shelf.items.isEmpty || isDropTargeted ? [6, 5] : [])
                )

            if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 24, weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                    Text(isDropTargeted ? "Let go to keep it here" : "Drop files on the notch to keep them here")
                        .font(.system(size: 12, weight: .medium))
                    Text("Drag them out anywhere later, or press Command-V to paste")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.tertiary)
                }
                .foregroundStyle(Color.white.opacity(0.7))
            } else {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            if shelf.items.count > 1 {
                                ShelfStackTile(shelf: shelf)
                                Rectangle()
                                    .fill(Color.white.opacity(0.1))
                                    .frame(width: 1, height: 56)
                                    .padding(.horizontal, 4)
                            }
                            ForEach(shelf.items) { item in
                                ShelfItemView(item: item, shelf: shelf)
                                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                            }
                        }
                        .frame(maxHeight: .infinity)
                        .animation(Theme.spring, value: shelf.items.map(\.id))
                    }
                    .mask(
                        HStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                        }
                    )
                    DropMoreTile()
                }
            }
        }
        .scaleEffect(isDropTargeted ? 1.01 : 1)
        .animation(Theme.spring, value: isDropTargeted)
    }
}

/// A recently removed file: click Restore to put it back on the shelf.
private struct RecentTile: View {
    let item: ShelfItem
    var restore: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 52, height: 52)
                .opacity(0.75)
            Text(item.name)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 92)
            Button("Restore", action: restore)
                .buttonStyle(PillButtonStyle())
                .opacity(hover ? 1 : 0.7)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(hover ? 0.08 : 0)))
        .onHover { hover = $0 }
        .help(item.path)
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
    }
}

struct ShelfItemView: View {
    let item: ShelfItem
    @ObservedObject var shelf: ShelfStore
    @State private var isHovering = false

    private var isSelected: Bool { shelf.selection.contains(item.id) }

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 62, height: 62)
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
            Text(item.name)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 92)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.32) : Color.white.opacity(isHovering ? 0.1 : 0))
        )
        // Click, Command-click, double-click, right-click and multi-file drags are handled in AppKit.
        .overlay(ShelfTileInteraction(item: item, shelf: shelf, menu: { ShelfMenuBuilder(shelf: shelf, item: item).build() }))
        .scaleEffect(isHovering ? 1.04 : 1)
        .animation(Motion.spring(response: 0.25, dampingFraction: 0.7), value: isHovering)
        .overlay(alignment: .topTrailing) {
            if isHovering {
                Button {
                    withAnimation(Theme.spring) { shelf.remove(item) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.black, Color.white.opacity(0.9))
                }
                .buttonStyle(.plain)
                .help("Remove from shelf")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { isHovering = $0 }
        .help(item.path)
    }
}

/// The last spot on the shelf: a dashed outline that says more files can go here.
private struct DropMoreTile: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "plus")
                .font(.system(size: 16, weight: .medium))
            Text("Drop here")
                .font(.system(size: 10.5))
                .lineLimit(1)
        }
        .foregroundStyle(Color.white.opacity(0.35))
        .frame(width: 84, height: 84)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        )
    }
}

/// The cards on the Home tab that can be turned off.
enum HomeCard: String, CaseIterable, Identifiable {
    case music, weather, today, battery, claude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .music: return "Now playing"
        case .weather: return "Weather"
        case .today: return "Next event"
        case .battery: return "Battery"
        case .claude: return "Claude usage"
        }
    }
}

// MARK: Claude Code usage

/// Your plan's session and weekly limits (shared by the Claude app, Cowork, Chrome and Code) when they
/// can be read, then today's and this week's Claude Code use with a bar for each of the last 7 days.
/// Click to switch between limits, tokens and replies.
struct ClaudeUsageCard: View {
    @ObservedObject var usage: ClaudeUsage
    @State private var mode = 0

    private enum Mode { case limits, tokens, replies }

    private var modes: [Mode] {
        (usage.limits != nil ? [.limits] : []) + (usage.found ? [.tokens, .replies] : [])
    }

    var body: some View {
        let today = usage.today ?? ClaudeUsage.Day(date: Date())
        let week = usage.week
        let list = modes
        let current = list.isEmpty ? Mode.tokens : list[mode % list.count]
        NotchCard(padding: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    switch current {
                    case .limits:
                        Text(Self.percent(usage.limits?.session).map { "\($0) session" } ?? "Session")
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(Self.percent(usage.limits?.week).map { "\($0) this week" } ?? "Week")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    case .tokens:
                        Text("\(ClaudeUsage.short(today.tokens)) today")
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text("\(ClaudeUsage.short(week.tokens)) this week")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    case .replies:
                        Text("\(today.replies) replies today")
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text("\(week.replies) this week")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if current == .limits, let limits = usage.limits {
                    LimitBars(session: limits.session, week: limits.week)
                        .frame(width: 44, height: 28)
                } else {
                    WeekBars(days: usage.days, showReplies: current == .replies)
                        .frame(width: 44, height: 28)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { mode += 1 }
        .help(helpText(today: today, week: week))
        .onAppear {
            usage.refresh()
            usage.refreshLimits(minInterval: 60)
        }
    }

    static func percent(_ fraction: Double?) -> String? {
        fraction.map { "\(Int(($0 * 100).rounded()))%" }
    }

    private static let resetFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private func helpText(today: ClaudeUsage.Day, week: ClaudeUsage.Day) -> String {
        var lines: [String] = ["Click to switch between plan limits, tokens and replies."]
        if let limits = usage.limits {
            lines.append("Plan limits, shared by the Claude app, Cowork, Claude in Chrome and Claude Code:")
            if let session = Self.percent(limits.session) {
                lines.append("Session: \(session) used" + (limits.sessionResets.map { ", resets \(Self.resetFormat.string(from: $0))" } ?? ""))
            }
            if let weekUsed = Self.percent(limits.week) {
                lines.append("Week: \(weekUsed) used" + (limits.weekResets.map { ", resets \(Self.resetFormat.string(from: $0))" } ?? ""))
            }
        } else if let problem = usage.limitsProblem, !problem.isEmpty {
            lines.append(problem)
        }
        if usage.found {
            lines.append("Claude Code on this Mac today: \(today.replies) replies, \(ClaudeUsage.short(today.input)) in, \(ClaudeUsage.short(today.output)) out, \(ClaudeUsage.short(today.cacheWrite)) cache writes, \(ClaudeUsage.short(today.cacheRead)) cache reads")
            lines.append("Last 7 days: \(week.replies) replies, \(ClaudeUsage.short(week.tokens)) tokens plus \(ClaudeUsage.short(week.cacheRead)) cache reads")
        }
        return lines.joined(separator: "\n")
    }
}

/// Two bars: the session limit on top, the weekly limit below. Orange, amber past 75%, red past 90%.
private struct LimitBars: View {
    let session: Double?
    let week: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            bar(session)
            bar(week)
        }
    }

    private func bar(_ value: Double?) -> some View {
        let used = min(max(value ?? 0, 0), 1)
        let color: Color = used >= 0.9 ? .red : used >= 0.75 ? Color(red: 0.98, green: 0.72, blue: 0.25) : Color(red: 0.85, green: 0.47, blue: 0.34)
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule().fill(color).frame(width: max(4, proxy.size.width * used))
            }
        }
        .frame(height: 6)
        .opacity(value == nil ? 0.3 : 1)
    }
}

private struct WeekBars: View {
    let days: [ClaudeUsage.Day]
    let showReplies: Bool

    var body: some View {
        let values = days.map { showReplies ? $0.replies : $0.tokens }
        let top = max(values.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(index == values.count - 1 ? Color(red: 0.85, green: 0.47, blue: 0.34) : Color.white.opacity(0.35))
                    .frame(height: max(2, 28 * CGFloat(value) / CGFloat(top)))
            }
        }
    }
}
