import AppKit
import SwiftUI

/// The full player: big album art, a progress bar you can drag, lyrics when Apple Music has them, and the output device.
struct MusicTab: View {
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var audio: AudioService
    @AppStorage(Prefs.Key.showMusic) private var showMusic = true
    @State private var showLyrics = false

    var body: some View {
        let tint = ActivityTint.accent.color(accent: nowPlaying.accent)
        if showMusic, let track = nowPlaying.track {
            HStack(alignment: .top, spacing: 18) {
                ArtworkView(image: nowPlaying.artwork, fallbackIcon: track.player.icon, size: 148, radius: 22, glow: tint)
                    .animation(.spring(response: 0.5, dampingFraction: 0.8), value: nowPlaying.artwork != nil)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 17, weight: .bold))
                                .lineLimit(1)
                            Text(track.album.isEmpty ? track.artist : "\(track.artist) · \(track.album)")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if nowPlaying.lyrics != nil {
                            Button {
                                withAnimation(Theme.spring) { showLyrics.toggle() }
                            } label: {
                                Image(systemName: "quote.bubble.fill")
                                    .foregroundStyle(showLyrics ? tint : Color.white.opacity(0.6))
                            }
                            .buttonStyle(CircleIconButtonStyle(size: 26, filled: showLyrics))
                            .help("Lyrics")
                        }
                        OutputMenu(audio: audio)
                    }

                    if showLyrics, let lyrics = nowPlaying.lyrics {
                        ScrollView(.vertical, showsIndicators: false) {
                            Text(lyrics)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(tint)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
                        .transition(.opacity)
                    } else {
                        Spacer(minLength: 0)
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
                                    .foregroundStyle(Theme.tertiary)
                                }
                            }
                        }
                        HStack {
                            Spacer()
                            MediaControls(nowPlaying: nowPlaying, isPlaying: track.isPlaying, size: 19)
                            Spacer()
                        }
                        .overlay(alignment: .trailing) {
                            if track.isPlaying {
                                EqualizerBars(color: tint, barCount: 5, maxHeight: 16)
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(alignment: .leading) {
                // A soft wash of the album's color behind the art.
                Circle()
                    .fill(tint.opacity(nowPlaying.artwork == nil ? 0 : 0.22))
                    .frame(width: 260, height: 260)
                    .blur(radius: 70)
                    .offset(x: -60)
                    .allowsHitTesting(false)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
                Text(showMusic ? "Nothing playing" : "Music is turned off in Settings")
                    .font(.system(size: 14, weight: .semibold))
                Text(nowPlaying.permissionDenied
                     ? "Allow Brimstash to control Music or Spotify in System Settings, Privacy & Security, Automation."
                     : "Play something in Music or Spotify and it shows up here.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.1)))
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
            HStack(alignment: .top, spacing: 14) {
                MonthGrid(calendar: calendar)
                    .frame(width: 250)
                VStack(alignment: .leading, spacing: 7) {
                    Text(dayTitle)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                    if calendar.dayEvents.isEmpty {
                        Text("No events")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(calendar.dayEvents) { event in
                                    EventRow(event: event)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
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

    var body: some View {
        let cal = Calendar.current
        let month = calendar.shownMonth
        let days = cal.range(of: .day, in: .month, for: month) ?? 1..<31
        let firstWeekday = cal.component(.weekday, from: month)
        let leading = (firstWeekday - cal.firstWeekday + 7) % 7
        let symbols = Self.weekdaySymbols(calendar: cal)

        VStack(spacing: 4) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Spacer()
                Button { calendar.moveMonth(by: -1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(CircleIconButtonStyle(size: 20))
                Button { calendar.moveMonth(by: 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(CircleIconButtonStyle(size: 20))
            }
            .font(.system(size: 10, weight: .bold))

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                }
                ForEach(0..<leading, id: \.self) { index in
                    Color.clear.frame(height: 18).id("pad\(index)")
                }
                ForEach(Array(days), id: \.self) { day in
                    dayCell(day, month: month)
                }
            }
        }
    }

    private func dayCell(_ day: Int, month: Date) -> some View {
        let cal = Calendar.current
        let date = cal.date(byAdding: .day, value: day - 1, to: month) ?? month
        let isToday = cal.isDateInToday(date)
        let isSelected = cal.isDate(date, inSameDayAs: calendar.selectedDay)
        return Button {
            withAnimation(Theme.spring) { calendar.select(day: date) }
        } label: {
            VStack(spacing: 1) {
                Text("\(day)")
                    .font(.system(size: 10.5, weight: isToday ? .heavy : .medium, design: .rounded))
                    .foregroundStyle(isToday ? Color.black : Color.white.opacity(0.88))
                    .frame(width: 20, height: 16)
                    .background(
                        Circle()
                            .fill(isToday ? ActivityTint.red.color() : (isSelected ? Color.white.opacity(0.2) : .clear))
                            .frame(width: 19, height: 19)
                    )
                Circle()
                    .fill(Color.white.opacity(calendar.busyDays.contains(day) ? 0.55 : 0))
                    .frame(width: 3, height: 3)
            }
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private static func weekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }
}
