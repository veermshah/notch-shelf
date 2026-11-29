import AppKit
import SwiftUI

struct MediaTab: View {
    @ObservedObject var nowPlaying: NowPlayingService
    @ObservedObject var calendar: CalendarService

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            NowPlayingCard(nowPlaying: nowPlaying)
                .frame(width: 330, alignment: .leading)
            SectionDivider()
            UpNextCard(calendar: calendar)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct NowPlayingCard: View {
    @ObservedObject var nowPlaying: NowPlayingService
    @AppStorage(Prefs.Key.showMusic) private var showMusic = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(text: "Now Playing")
            if !showMusic {
                HintText(text: "Music is turned off in Settings.")
            } else if let track = nowPlaying.track {
                HStack(spacing: 10) {
                    Image(nsImage: track.player.icon)
                        .resizable()
                        .frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                if let duration = track.duration, duration > 0 {
                    TrackProgress(track: track, duration: duration)
                }
                HStack(spacing: 22) {
                    controlButton("backward.fill", .previous)
                    controlButton(track.isPlaying ? "pause.fill" : "play.fill", .playPause, size: 18)
                    controlButton("forward.fill", .next)
                }
                .frame(maxWidth: .infinity)
            } else if nowPlaying.permissionDenied {
                HintText(text: "Allow Notch Shelf to control Music or Spotify in System Settings, Privacy & Security, Automation.")
            } else {
                HintText(text: "Nothing playing in Music or Spotify.")
            }
        }
    }

    private func controlButton(_ symbol: String, _ command: NowPlayingService.Command, size: CGFloat = 14) -> some View {
        Button {
            nowPlaying.send(command)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct TrackProgress: View {
    let track: NowPlayingService.Track
    let duration: Double

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let elapsed = track.elapsed(at: context.date)
            VStack(spacing: 3) {
                ProgressView(value: min(max(elapsed, 0), duration), total: duration)
                    .progressViewStyle(.linear)
                    .tint(Color.white)
                HStack {
                    Text(Self.format(elapsed))
                    Spacer()
                    Text(Self.format(duration))
                }
                .font(.system(size: 9).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.5))
            }
        }
    }

    static func format(_ seconds: Double) -> String {
        let total = max(Int(seconds), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct UpNextCard: View {
    @ObservedObject var calendar: CalendarService
    @AppStorage(Prefs.Key.calendarEnabled) private var enabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CardTitle(text: "Up Next")
            if !enabled {
                HintText(text: "See the rest of today's events from Calendar. Read on this Mac only.")
                Button("Turn On") {
                    enabled = true
                    calendar.enable()
                }
                .buttonStyle(PillButtonStyle())
            } else if calendar.access == .denied {
                HintText(text: "Calendar access is off. Allow it in System Settings, Privacy & Security, Calendars.")
            } else if calendar.events.isEmpty {
                HintText(text: "Nothing else on your calendar today.")
            } else {
                ForEach(calendar.events.prefix(4)) { event in
                    EventRow(event: event)
                }
            }
        }
        .onAppear {
            if enabled { calendar.enable() }
        }
    }
}

private struct EventRow: View {
    let event: CalendarService.Event

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.color.map { Color(nsColor: $0) } ?? Color.blue)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 10))
                    .foregroundStyle(event.isNow ? Color.green : Color.white.opacity(0.55))
            }
        }
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        let range = "\(formatter.string(from: event.start)) to \(formatter.string(from: event.end))"
        return event.isNow ? "Now, until \(formatter.string(from: event.end))" : range
    }
}
