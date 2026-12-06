import AppKit
import SwiftUI

/// Quick controls: keep awake, sound, Bluetooth devices, Shortcuts and window snapping.
struct ControlsTab: View {
    let services: NotchServices

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 10) {
                CaffeinateTile(caffeinate: services.caffeinate)
                SoundTile(audio: services.audio, mixer: services.appVolumes)
            }
            .frame(maxWidth: 236)
            BluetoothCard(bluetooth: services.bluetooth, batteries: services.devices)
                .frame(maxWidth: 236)
            ShortcutsCard(shortcuts: services.shortcuts)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct CaffeinateTile: View {
    @ObservedObject var caffeinate: CaffeinateService

    var body: some View {
        let tint = ActivityTint.yellow.color()
        HStack(spacing: 10) {
            Button {
                withAnimation(Theme.spring) { caffeinate.toggle() }
            } label: {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(caffeinate.isActive ? tint : Color(white: 0.6))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(caffeinate.isActive ? tint.opacity(0.18) : Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 1) {
                Text("Keep Awake")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(statusText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(CaffeinateService.Duration.allCases) { duration in
                    Button(duration.title) { caffeinate.start(duration) }
                }
                if caffeinate.isActive {
                    Divider()
                    Button("Turn Off") { caffeinate.stop() }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardFill))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
    }

    private var statusText: String {
        guard caffeinate.isActive else { return "Off" }
        if let end = caffeinate.endsAt { return "On until \(TimeText.shortTime(end))" }
        return "On"
    }
}

private struct SoundTile: View {
    @ObservedObject var audio: AudioService
    @ObservedObject var mixer: AppVolumes

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                CardTitle(text: "Sound", symbol: "speaker.wave.2.fill")
                Spacer()
                Text(audio.outputs.first(where: { $0.id == audio.defaultOutput })?.name ?? "No output")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                OutputMenu(audio: audio)
            }
            .frame(height: 22)
            HStack(spacing: 8) {
                Button {
                    audio.setMuted(!audio.isMuted)
                } label: {
                    Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(CircleIconButtonStyle(size: 22))
                VolumeSlider(value: audio.isMuted ? 0 : audio.volume) { audio.setVolume($0) }
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(white: 0.55))
            }
            if !mixer.apps.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(mixer.apps) { app in
                            AppVolumeRow(app: app) { mixer.setLevel($0, for: app) }
                        }
                        if let notice = mixer.notice {
                            Text(notice)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(10)
        .onAppear { mixer.setVisible(true) }
        .onDisappear { mixer.setVisible(false) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardFill))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
    }
}

private struct BluetoothCard: View {
    @ObservedObject var bluetooth: BluetoothService
    @ObservedObject var batteries: DeviceBatteryService
    @AppStorage(Prefs.Key.bluetoothEnabled) private var enabled = false

    var body: some View {
        NotchCard(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                CardTitle(text: "Bluetooth", symbol: "wave.3.right")
                    .frame(height: 20)
                if !enabled {
                    HintText(text: "Connect paired headphones, keyboards and more with one click, and see when they connect.")
                    Button("Turn On") {
                        enabled = true
                        bluetooth.start()
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                } else if bluetooth.devices.isEmpty {
                    HintText(text: "No paired devices. If macOS asked for Bluetooth access, allow it in System Settings, Privacy & Security, Bluetooth.")
                } else {
                    FadingScroll(bottom: 16) {
                        VStack(spacing: 3) {
                            ForEach(bluetooth.devices) { device in
                                Button { bluetooth.toggle(device) } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: device.symbol)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(device.isConnected ? Color.white : Color.white.opacity(0.6))
                                            .frame(width: 24, height: 24)
                                            .background(Circle().fill(device.isConnected ? Color.white.opacity(0.22) : Color.white.opacity(0.1)))
                                        Text(device.name)
                                            .font(.system(size: 12))
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if bluetooth.busyID == device.id {
                                            ProgressView().controlSize(.mini)
                                        } else if device.isConnected, let level = batteries.battery(for: device.name)?.lowest {
                                            Text("\(level)%")
                                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                                .foregroundStyle(Theme.secondary)
                                                .help(batteries.battery(for: device.name)?.compact ?? "")
                                            Circle()
                                                .fill(ActivityTint.green.color())
                                                .frame(width: 6, height: 6)
                                        } else if device.isConnected {
                                            Circle()
                                                .fill(ActivityTint.green.color())
                                                .frame(width: 6, height: 6)
                                                .help("Connected")
                                        } else {
                                            Text("Connect")
                                                .font(.system(size: 10.5, weight: .medium))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Capsule().fill(Color.white.opacity(0.14)))
                                        }
                                    }
                                    .padding(.vertical, 2)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .onAppear { if enabled { bluetooth.start() } }
    }
}

private struct ShortcutsCard: View {
    @ObservedObject var shortcuts: ShortcutsService

    var body: some View {
        NotchCard(padding: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardTitle(text: "Shortcuts", symbol: "square.stack.3d.up.fill")
                        .frame(height: 20)
                    Spacer()
                    if let result = shortcuts.lastResult {
                        Text(result)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.tertiary)
                            .lineLimit(1)
                    }
                    Button { shortcuts.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(CircleIconButtonStyle(size: 20))
                        .font(.system(size: 9, weight: .bold))
                        .help("Reload your Shortcuts")
                }
                if shortcuts.names.isEmpty {
                    HintText(text: "Your Shortcuts show up here. Make some in the Shortcuts app.")
                } else {
                    FadingScroll(bottom: 16) {
                        VStack(spacing: 2) {
                            ForEach(shortcuts.names, id: \.self) { name in
                                ShortcutRow(name: name, isRunning: shortcuts.running == name) { shortcuts.run(name) }
                            }
                        }
                        .padding(.bottom, 16)
                    }
                    .mask(
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
                        }
                    )
                }
            }
        }
    }
}

/// One shortcut: its full name, with a run button that shows on hover.
private struct ShortcutRow: View {
    let name: String
    let isRunning: Bool
    var run: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: 8) {
                let style = Self.style(for: name)
                Image(systemName: style.symbol)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(style.color))
                Text(name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if isRunning {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white.opacity(isHovering ? 0.9 : 0.5))
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(isHovering ? 0.1 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    /// The Shortcuts command line doesn't give a shortcut's own icon, so each name gets a steady color and a glyph
    /// guessed from its words.
    private static func style(for name: String) -> (symbol: String, color: Color) {
        let lower = name.lowercased()
        let symbol: String
        if lower.contains("focus") { symbol = "moon.fill" }
        else if lower.contains("water") || lower.contains("drink") { symbol = "drop.fill" }
        else if lower.contains("screenshot") || lower.contains("photo") || lower.contains("image") { symbol = "photo.fill" }
        else if lower.contains("meeting") || lower.contains("note") { symbol = "note.text" }
        else if lower.contains("light") || lower.contains("home") { symbol = "lightbulb.fill" }
        else if lower.contains("music") || lower.contains("play") { symbol = "music.note" }
        else { symbol = "square.stack.3d.up.fill" }
        let palette: [Color] = [
            Color(red: 0.36, green: 0.42, blue: 0.95), Color(red: 0.20, green: 0.68, blue: 0.95),
            Color(red: 0.95, green: 0.45, blue: 0.35), Color(red: 0.62, green: 0.40, blue: 0.92),
            Color(red: 0.95, green: 0.70, blue: 0.20), Color(red: 0.25, green: 0.75, blue: 0.55),
        ]
        let hash = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return (symbol, palette[hash % palette.count])
    }
}

/// One app that is playing sound: its icon, its own volume, and the level as a percentage.
private struct AppVolumeRow: View {
    let app: AppVolumes.App
    var onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let icon = NSRunningApplication(processIdentifier: app.pid)?.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.fill").resizable().foregroundStyle(Theme.secondary)
                }
            }
            .frame(width: 16, height: 16)
            .frame(width: 22)
            VolumeSlider(value: app.level, onChange: onChange)
            Text("\(Int((app.level * 100).rounded()))")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.secondary)
                .frame(width: 22, alignment: .trailing)
        }
        .frame(height: 20)
        .help("\(app.name) volume. Double-click the number to reset.")
        .onTapGesture(count: 2) { onChange(1) }
    }
}

/// A volume slider drawn by GoldenNotch, so the knob stays white when the panel isn't the key window.
private struct VolumeSlider: View {
    let value: Double
    var onChange: (Double) -> Void
    @State private var dragValue: Double?

    var body: some View {
        GeometryReader { proxy in
            let shown = min(max(dragValue ?? value, 0), 1)
            let knob: CGFloat = 14
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16)).frame(height: 4)
                Capsule().fill(Color.white.opacity(0.9)).frame(width: max(4, (proxy.size.width - knob) * shown + knob / 2), height: 4)
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .frame(width: knob, height: knob)
                    .offset(x: (proxy.size.width - knob) * shown)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let next = min(max((drag.location.x - knob / 2) / max(proxy.size.width - knob, 1), 0), 1)
                        dragValue = next
                        onChange(next)
                    }
                    .onEnded { _ in dragValue = nil }
            )
        }
        .frame(height: 18)
    }
}
