import AppKit
import SwiftUI

/// Quick controls: keep awake, sound, Bluetooth devices, Shortcuts and window snapping.
struct ControlsTab: View {
    let services: NotchServices

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 10) {
                CaffeinateTile(caffeinate: services.caffeinate)
                SoundTile(audio: services.audio)
            }
            .frame(width: 236)
            BluetoothCard(bluetooth: services.bluetooth)
                .frame(width: 236)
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
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(caffeinate.isActive ? Color.black : Color.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(caffeinate.isActive ? tint : Color.white.opacity(0.12)))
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
    }

    private var statusText: String {
        guard caffeinate.isActive else { return "Off" }
        if let end = caffeinate.endsAt { return "On until \(TimeText.shortTime(end))" }
        return "On"
    }
}

private struct SoundTile: View {
    @ObservedObject var audio: AudioService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardTitle(text: "Sound", symbol: "speaker.wave.2.fill")
                Spacer()
                OutputMenu(audio: audio)
            }
            HStack(spacing: 8) {
                Button {
                    audio.setMuted(!audio.isMuted)
                } label: {
                    Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(CircleIconButtonStyle(size: 22))
                Slider(
                    value: Binding(get: { audio.isMuted ? 0 : audio.volume }, set: { audio.setVolume($0) }),
                    in: 0...1
                )
                .controlSize(.small)
                .tint(.white)
            }
            Text(audio.outputs.first(where: { $0.id == audio.defaultOutput })?.name ?? "No output")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.tertiary)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.cardFill))
    }
}

private struct BluetoothCard: View {
    @ObservedObject var bluetooth: BluetoothService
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
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 3) {
                            ForEach(bluetooth.devices) { device in
                                Button { bluetooth.toggle(device) } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: device.symbol)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(device.isConnected ? Color.white : Color.white.opacity(0.6))
                                            .frame(width: 24, height: 24)
                                            .background(Circle().fill(device.isConnected ? ActivityTint.blue.color() : Color.white.opacity(0.1)))
                                        Text(device.name)
                                            .font(.system(size: 12))
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if bluetooth.busyID == device.id {
                                            ProgressView().controlSize(.mini)
                                        } else if device.isConnected {
                                            Text("Connected")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(Theme.tertiary)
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
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 3) {
                            ForEach(shortcuts.names, id: \.self) { name in
                                ShortcutRow(name: name, isRunning: shortcuts.running == name) { shortcuts.run(name) }
                            }
                        }
                        .padding(.bottom, 14)
                    }
                    .mask(
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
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
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.1)))
                Text(name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if isRunning {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.white.opacity(isHovering ? 0.9 : 0.3))
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(isHovering ? 0.1 : 0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
