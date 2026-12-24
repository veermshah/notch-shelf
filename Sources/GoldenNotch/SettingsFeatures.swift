import SwiftUI

// Settings for the parts that watch the Mac: the volume and brightness pop-ups, lyrics, downloads and status changes.

/// Says whether GoldenNotch has Accessibility, with a button that asks for it.
struct AccessibilityRow: View {
    var need = "Needs Accessibility permission"
    @State private var allowed = WindowSnapper.isTrusted

    var body: some View {
        HStack {
            Label(allowed ? "Accessibility allowed" : need, systemImage: allowed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(allowed ? Color.green : Color.orange)
            Spacer()
            if !allowed { Button("Allow…") { ClipboardPaster.openAccessSettings() } }
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in allowed = WindowSnapper.isTrusted }
    }
}

struct LevelSettings: View {
    @AppStorage(Prefs.Extra.systemHUD) private var systemHUD = false
    @AppStorage(Prefs.Key.volumeHUD) private var volumeHUD = false

    var body: some View {
        Section("Volume and brightness") {
            Toggle("Show them in the notch instead of the macOS pop-ups", isOn: $systemHUD)
            if systemHUD {
                AccessibilityRow()
                Caption("The volume, brightness and keyboard light keys show in the notch, and the macOS pop-ups stay away. Hold Option and Shift for smaller steps. A TV or monitor that macOS can't control keeps working as before.")
            } else {
                Toggle("Also show volume changes in the notch", isOn: $volumeHUD)
                Caption("The macOS pop-up shows too. This one needs no permission.")
            }
        }
    }
}

struct LyricsSettings: View {
    @AppStorage(Prefs.Extra.onlineLyrics) private var onlineLyrics = false
    @AppStorage(Prefs.Extra.lyricsInNotch) private var lyricsInNotch = false
    @AppStorage(Prefs.Extra.lockScreenPlayer) private var lockScreenPlayer = false

    var body: some View {
        Section("Lyrics and lock screen") {
            Toggle("Look up lyrics that follow the song", isOn: $onlineLyrics)
            Toggle("Show the line being sung under the closed notch", isOn: $lyricsInNotch)
            Caption("Lyrics saved with a song in Apple Music are read on this Mac. For everything else, GoldenNotch asks lrclib.net, a free lyrics library, with the song's title, artist, album and length. That's off unless you turn it on.")
            Toggle("Show what's playing on the lock screen (experimental)", isOn: $lockScreenPlayer)
            Caption("macOS has no official way to do this, so an update may stop it working. Your song's name is then visible while the Mac is locked.")
        }
    }
}

struct StatusSettings: View {
    @AppStorage(Prefs.Extra.signals) private var signals = Prefs.Extra.signalsDefault
    @AppStorage(Prefs.Extra.downloads) private var downloads = false
    @AppStorage(Prefs.Extra.downloadsToShelf) private var downloadsToShelf = false
    @ObservedObject private var watcher = DownloadWatcher.shared

    var body: some View {
        Section("Downloads") {
            Toggle("Show downloads in the notch", isOn: $downloads)
            if downloads {
                Toggle("Put finished downloads on the shelf", isOn: $downloadsToShelf)
                if watcher.isDenied {
                    Caption("macOS isn't letting GoldenNotch look in Downloads. Allow it in System Settings, Privacy & Security, Files & Folders, then turn this off and on again.")
                }
            }
            Caption("Shows how far along a file is and says when it's done. macOS asks once if GoldenNotch may look in your Downloads folder.")
        }
        Section("Status changes") {
            ForEach(StatusSignal.allCases) { signal in
                Toggle(signal.title, isOn: member(signal.rawValue))
            }
            Caption("Each one shows in the notch for a moment. A recording shows for as long as it lasts.")
        }
    }

    private func member(_ name: String) -> Binding<Bool> {
        Binding(
            get: { signals.split(separator: ",").contains(Substring(name)) },
            set: { on in
                var list = signals.split(separator: ",").map(String.init).filter { $0 != name }
                if on { list.append(name) }
                signals = list.joined(separator: ",")
            }
        )
    }
}
