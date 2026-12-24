import AppKit
import SwiftUI

/// The full player: big album art, a progress bar you can drag, lyrics that follow the song, and the output device.
struct MusicTab: View {
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var audio: AudioService
    @ObservedObject private var lyrics = LyricsService.shared
    @AppStorage(Prefs.Key.showMusic) private var showMusic = true

    var body: some View {
        let tint = ActivityTint.accent.color(accent: nowPlaying.accent)
        if showMusic, let track = nowPlaying.track {
            NotchCard(padding: 0) {
            HStack(alignment: .center, spacing: 18) {
                ArtworkView(image: nowPlaying.artwork, fallbackIcon: track.player.icon, size: 126, radius: 18, glow: tint)
                    .animation(Motion.spring(response: 0.5, dampingFraction: 0.8), value: nowPlaying.artwork != nil)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(track.title)
                            .font(.system(size: 17, weight: .bold))
                            .lineLimit(1)
                        if track.isPlaying {
                            EqualizerBars(color: tint, barCount: 4, maxHeight: 12)
                        }
                    }
                    Text(track.album.isEmpty ? track.artist : "\(track.artist) · \(track.album)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .padding(.top, 3)

                    if lyrics.isShown, let synced = lyrics.synced {
                        FollowingLyrics(lyrics: synced, track: track, tint: tint) { seconds in nowPlaying.seek(to: seconds) }
                            .padding(.top, 6)
                            .transition(.opacity)
                    } else if lyrics.isShown, let plain = lyrics.plain {
                        ScrollView(.vertical, showsIndicators: false) {
                            Text(plain)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(tint)
                                .lineSpacing(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                        }
                        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
                        .padding(.top, 6)
                        .transition(.opacity)
                    } else if let duration = track.duration, duration > 0 {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let elapsed = track.elapsed(at: context.date)
                            VStack(spacing: 4) {
                                Scrubber(elapsed: elapsed, duration: duration, tint: tint) { seconds in
                                    nowPlaying.seek(to: seconds)
                                }
                                HStack {
                                    Text(TimeText.clock(elapsed))
                                    Spacer()
                                    Text("-" + TimeText.clock(max(duration - elapsed, 0)))
                                }
                                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(Color(white: 0.58))
                            }
                        }
                        .padding(.top, 16)
                    }

                    HStack(spacing: 6) {
                        Spacer()
                        MediaControls(nowPlaying: nowPlaying, isPlaying: track.isPlaying, size: 18)
                        Spacer()
                    }
                    .overlay(alignment: .trailing) {
                        HStack(spacing: 6) {
                            if lyrics.isLoading {
                                ProgressView().controlSize(.mini).frame(width: 26, height: 26).help("Looking for lyrics")
                            } else if lyrics.hasLyrics {
                                Button {
                                    withAnimation(Theme.spring) { lyrics.isShown.toggle() }
                                } label: {
                                    Image(systemName: "quote.bubble.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(lyrics.isShown ? tint : Color(white: 0.7))
                                        .frame(width: 26, height: 26)
                                        .background(Circle().fill(Color.white.opacity(lyrics.isShown ? 0.16 : 0)))
                                }
                                .buttonStyle(.plain)
                                .help("Lyrics")
                            }
                            OutputMenu(audio: audio)
                        }
                    }
                    .padding(.top, 10)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(alignment: .leading) {
                // A soft wash of the album's color behind the art.
                Circle()
                    .fill(tint.opacity(nowPlaying.artwork == nil ? 0 : 0.22))
                    .frame(width: 260, height: 260)
                    .blur(radius: 70)
                    .offset(x: -60)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                Text(showMusic ? "Nothing playing" : "Music is turned off in Settings")
                    .font(.system(size: 14, weight: .semibold))
                Text(nowPlaying.permissionDenied
                     ? "Allow GoldenNotch to control Music or Spotify in System Settings, Privacy & Security, Automation."
                     : "Play something in Music or Spotify and it shows up here.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Lyrics that keep the line being sung in the middle. Click a line to jump to it.
struct FollowingLyrics: View {
    let lyrics: SyncedLyrics
    let track: NowPlayingService.Track
    let tint: Color
    let seek: (Double) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { context in
            // A touch early, so the line has lit up by the time it is sung.
            Lines(lyrics: lyrics, current: lyrics.index(at: track.elapsed(at: context.date) + 0.15), tint: tint, seek: seek)
                .equatable()
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                                     .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    /// Redrawn only when another line starts, not with every tick of the clock.
    private struct Lines: View, Equatable {
        let lyrics: SyncedLyrics
        let current: Int?
        let tint: Color
        let seek: (Double) -> Void

        static func == (a: Lines, b: Lines) -> Bool { a.current == b.current && a.lyrics == b.lyrics && a.tint == b.tint }

        var body: some View {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(lyrics.lines) { line in row(line) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Room for the first and last lines to reach the middle too.
                    .padding(.vertical, 56)
                }
                .onAppear { proxy.scrollTo(current ?? 0, anchor: .center) }
                .onChange(of: current) { line in
                    withAnimation(Motion.spring(response: 0.5, dampingFraction: 0.86)) { proxy.scrollTo(line ?? 0, anchor: .center) }
                }
                .onChange(of: lyrics) { _ in proxy.scrollTo(current ?? 0, anchor: .center) }
            }
        }

        private func row(_ line: SyncedLyrics.Line) -> some View {
            let isCurrent = line.id == current
            let isPast = current.map { line.id < $0 } ?? false
            return Button { seek(line.time) } label: {
                Text(line.text.isEmpty ? "♪" : line.text)
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .foregroundStyle(isCurrent ? Color.white : Color.white.opacity(isPast ? 0.28 : 0.45))
                    .shadow(color: isCurrent ? tint.opacity(0.7) : .clear, radius: 9)
                    .scaleEffect(isCurrent || Motion.reduced ? 1 : 0.94, anchor: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(line.id)
            .animation(Motion.spring(response: 0.4, dampingFraction: 0.8), value: isCurrent)
            .accessibilityLabel(line.text.isEmpty ? "Music" : line.text)
        }
    }
}

/// Picks where sound plays: built-in speakers, AirPods, a display and so on.
struct OutputMenu: View {
    @ObservedObject var audio: AudioService

    var body: some View {
        Menu {
            ForEach(audio.outputs) { device in
                Button {
                    audio.setDefaultOutput(device)
                } label: {
                    if device.id == audio.defaultOutput {
                        Label(device.name, systemImage: "checkmark")
                    } else {
                        Text(device.name)
                    }
                }
            }
        } label: {
            Image(systemName: currentSymbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(white: 0.7))
                .frame(width: 26, height: 26)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sound output")
    }

    private var currentSymbol: String {
        audio.outputs.first(where: { $0.id == audio.defaultOutput })?.symbol ?? "speaker.wave.2.fill"
    }
}

// MARK: Calendar

/// A month grid you can click through, with the picked day's events beside it.
struct CalendarTab: View {
    @ObservedObject var calendar: CalendarService
    @AppStorage(Prefs.Key.calendarEnabled) private var enabled = false

    var body: some View {
        if !enabled {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Calendar", symbol: "calendar")
                HintText(text: "See your month and today's events, read from the Calendar app on this Mac. Nothing leaves your Mac.")
                Button("Turn On Calendar") {
                    enabled = true
                    calendar.enable()
                }
                .buttonStyle(PillButtonStyle(prominent: true))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if calendar.access == .denied {
            HintText(text: "Calendar access is off. Allow it in System Settings, Privacy & Security, Calendars.")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            HStack(alignment: .top, spacing: 12) {
                NotchCard(padding: 10) {
                    MonthGrid(calendar: calendar)
                }
                .frame(width: 300)
                NotchCard(padding: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(dayTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(height: 18)
                        if calendar.dayEvents.isEmpty {
                            Text("No events")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.secondary)
                        } else {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(calendar.dayEvents) { event in
                                        EventRow(event: event, timesOnRight: true)
                                    }
                                }
                                .padding(.bottom, 12)
                            }
                            .mask(
                                VStack(spacing: 0) {
                                    Color.black
                                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                                }
                            )
                        }
                    }
                }
            }
            .onAppear { calendar.enable() }
        }
    }

    private var dayTitle: String {
        let day = calendar.selectedDay
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }
}

private struct MonthGrid: View {
    @ObservedObject var calendar: CalendarService

    /// One day in the grid. Days from the months before and after fill the first and last weeks, dimmed.
    private struct Cell: Identifiable {
        let id: String
        let date: Date
        let day: Int
        let inMonth: Bool
    }

    var body: some View {
        let cal = Calendar.current
        let month = calendar.shownMonth
        let weeks = Self.weeks(for: month, calendar: cal)
        let symbols = Self.weekdaySymbols(calendar: cal)
        let rowHeight: CGFloat = weeks.count > 5 ? 18 : 20

        VStack(spacing: 0) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { calendar.moveMonth(by: -1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(CircleIconButtonStyle(size: 20))
                Button { calendar.moveMonth(by: 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(CircleIconButtonStyle(size: 20))
            }
            .font(.system(size: 10, weight: .bold))
            .frame(height: 18)

            HStack(spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 3)
            .padding(.bottom, 1)

            ForEach(weeks.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(weeks[row]) { cell in
                        dayCell(cell, size: rowHeight)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: rowHeight)
            }
        }
    }

    private func dayCell(_ cell: Cell, size: CGFloat) -> some View {
        let cal = Calendar.current
        let isToday = cal.isDateInToday(cell.date)
        let isSelected = cal.isDate(cell.date, inSameDayAs: calendar.selectedDay)
        let busy = cell.inMonth && calendar.busyDays.contains(cell.day)
        let circle = size - 4
        return Button {
            withAnimation(Theme.spring) { calendar.select(day: cell.date) }
        } label: {
            VStack(spacing: 1) {
                Text("\(cell.day)")
                    .font(.system(size: 10.5, weight: isToday ? .bold : .regular, design: .rounded).monospacedDigit())
                    .foregroundStyle(isToday ? Color.white : Color.white.opacity(cell.inMonth ? 0.88 : 0.28))
                    .frame(width: circle, height: circle)
                    .background(
                        Circle().fill(isToday ? ActivityTint.red.color() : (isSelected ? Color.white.opacity(0.18) : .clear))
                    )
                Circle()
                    .fill(Color.white.opacity(0.6))
                    .frame(width: 3, height: 3)
                    .opacity(busy && !isToday ? 1 : 0)
            }
            .frame(height: size, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The month laid out as whole weeks, starting on the user's first weekday.
    private static func weeks(for month: Date, calendar cal: Calendar) -> [[Cell]] {
        let days = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let firstWeekday = cal.component(.weekday, from: month)
        let leading = (firstWeekday - cal.firstWeekday + 7) % 7
        let total = Int((Double(leading + days) / 7).rounded(.up)) * 7
        var cells: [Cell] = []
        for index in 0..<total {
            let date = cal.date(byAdding: .day, value: index - leading, to: month) ?? month
            let inMonth = index >= leading && index < leading + days
            cells.append(Cell(id: "d\(index)", date: date, day: cal.component(.day, from: date), inMonth: inMonth))
        }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
    }

    private static func weekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }
}
