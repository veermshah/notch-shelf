import AppKit
import AVFoundation
import Combine
import CoreLocation
import ServiceManagement
import Speech
import SwiftUI

/// First-run walkthrough: what the notch does, then each permission, one at a time, each optional.
struct OnboardingView: View {
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var buddy: BuddyController
    @ObservedObject var bluetooth: BluetoothService
    var onFinish: () -> Void
    /// The step to open on (screenshots render each one).
    var startAt: Step = .welcome

    enum Step: Int, CaseIterable {
        case welcome, shelf, weather, extras, controls, buddy, done
    }

    @State private var step: Step = .welcome

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.07, blue: 0.10), Color(red: 0.13, green: 0.10, blue: 0.20)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Group {
                    switch step {
                    case .welcome: WelcomeStep()
                    case .shelf: ShelfStep()
                    case .weather: WeatherStep(weather: weather)
                    case .extras: ExtrasStep(calendar: calendar)
                    case .controls: ControlsStep(bluetooth: bluetooth)
                    case .buddy: BuddyStep(buddy: buddy)
                    case .done: DoneStep()
                    }
                }
                // Welcome and Done sit in the middle; the steps between start at the same height, so their headers line up.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: step == .welcome || step == .done ? .center : .top)
                .padding(.horizontal, 48)
                .padding(.top, step == .welcome || step == .done ? 36 : 56)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                .id(step)

                footer
                    .padding(.horizontal, 32)
                    .padding(.bottom, 24)
            }
        }
        .frame(width: 700, height: 560)
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        .onAppear { if startAt != .welcome { step = startAt } }
    }

    private var footer: some View {
        HStack {
            if step == .welcome {
                Button("Skip Tour", action: onFinish)
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.6))
            } else {
                Button("Back") { go(-1) }
                    .buttonStyle(OnboardingButtonStyle(prominent: false))
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.rawValue) { item in
                    Capsule()
                        .fill(Color.white.opacity(item == step ? 0.9 : 0.25))
                        .frame(width: item == step ? 18 : 6, height: 6)
                }
            }
            Spacer()
            if step == .done {
                Button("Start Using It", action: onFinish)
                    .buttonStyle(OnboardingButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Continue") { go(1) }
                    .buttonStyle(OnboardingButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func go(_ delta: Int) {
        guard let next = Step(rawValue: step.rawValue + delta) else { return }
        withAnimation(.easeInOut(duration: 0.3)) { step = next }
    }
}

// MARK: Steps

private struct WelcomeStep: View {
    @State private var open = false

    var body: some View {
        VStack(spacing: 22) {
            NotchDemo(open: open)
                .frame(height: 160)
                .onAppear {
                    withAnimation(Motion.spring(response: 0.6, dampingFraction: 0.75).delay(0.4)) { open = true }
                }
            Text("Your notch, upgraded")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Hover over the notch and it opens into a panel with a file shelf, music, calendar, a timer and more. Your files, notes and clipboard stay on your Mac. A few optional features go online, and each says when.")
                .font(.system(size: 14))
                .lineSpacing(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.white.opacity(0.68))
                .frame(maxWidth: 540)
        }
        .padding(.bottom, 8)
    }
}

private struct ShelfStep: View {
    @AppStorage(Prefs.Extra.hoverOpens) private var hoverOpens = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(symbol: "tray.and.arrow.down.fill", title: "Open it, drop to keep", subtitle: "Point at the notch and it opens. Drag a file up there and the shelf holds it. The file stays where it was.")
            HStack(spacing: 12) {
                Text("Open the panel").font(.system(size: 13, weight: .semibold))
                Picker("", selection: $hoverOpens) {
                    Text("When I point at it").tag(true)
                    Text("When I click it").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            TabLegend()
            VStack(alignment: .leading, spacing: 10) {
                Tip(symbol: "keyboard", text: "Control-Option-N opens or closes it from anywhere.")
                Tip(symbol: "menubar.rectangle", text: "The tray icon in your menu bar has Settings, Add Files and Quit.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeatherStep: View {
    @ObservedObject var weather: WeatherService
    @AppStorage(Prefs.Key.locationMode) private var locationMode = Prefs.LocationMode.automatic.rawValue
    @AppStorage(Prefs.Key.units) private var units = Prefs.Units.fahrenheit.rawValue
    @AppStorage(Prefs.Key.cityLabel) private var cityLabel = ""
    @State private var cityQuery = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            StepHeader(symbol: "cloud.sun.fill", title: "Weather", subtitle: "Pick where to show the weather for. Only a rough location (about 1 km) is sent to the free Open-Meteo service.")
            HStack(spacing: 10) {
                Button {
                    locationMode = Prefs.LocationMode.automatic.rawValue
                    weather.refresh()
                } label: {
                    Label("Use My Location", systemImage: "location.fill")
                }
                .buttonStyle(OnboardingButtonStyle(prominent: locationMode == Prefs.LocationMode.automatic.rawValue))

                TextField("Or type a city", text: $cityQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                    .onSubmit(setCity)
                Button("Set City", action: setCity)
                    .buttonStyle(OnboardingButtonStyle(prominent: false))
            }
            Picker("", selection: $units) {
                Text("°F").tag(Prefs.Units.fahrenheit.rawValue)
                Text("°C").tag(Prefs.Units.celsius.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 120)
            .onChange(of: units) { _ in weather.refresh() }

            Group {
                if let now = weather.current {
                    Label("\(Int(now.temperature.rounded()))° and \(WeatherCode.description(now.code).lowercased()) at \(now.place)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                } else if let message = message ?? weather.message {
                    Label(message, systemImage: "info.circle")
                        .foregroundStyle(Color.white.opacity(0.7))
                }
            }
            .font(.system(size: 13))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func setCity() {
        let query = cityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        message = "Looking up \(query)..."
        weather.geocode(query) { result in
            switch result {
            case .success(let city):
                Prefs.city = city
                cityLabel = city.label
                locationMode = Prefs.LocationMode.city.rawValue
                message = nil
                weather.refresh()
            case .failure(let error):
                message = error.localizedDescription
            }
        }
    }
}

private struct ExtrasStep: View {
    @ObservedObject var calendar: CalendarService
    @AppStorage(Prefs.Key.showMusic) private var showMusic = true
    @AppStorage(Prefs.Key.calendarEnabled) private var calendarEnabled = false
    @AppStorage(Prefs.Key.clipboardEnabled) private var clipboardEnabled = false
    @AppStorage(Prefs.Key.batteryAlerts) private var batteryAlerts = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(symbol: "rectangle.topthird.inset.filled", title: "In the notch", subtitle: "Turn on what you want. You can change any of this later in Settings.")
            ToggleRow(symbol: "music.note", title: "Music in the notch", detail: "Shows what's playing in Music or Spotify, with controls. macOS asks once to let GoldenNotch control them.", isOn: $showMusic)
            ToggleRow(symbol: "calendar", title: "Today's calendar", detail: calendarDetail, isOn: $calendarEnabled)
                .onChange(of: calendarEnabled) { enabled in
                    if enabled { calendar.enable() }
                }
            ToggleRow(symbol: "doc.on.clipboard", title: "Clipboard history", detail: "Keeps the last 200 things you copied, saved on this Mac only. Skips passwords and anything that looks like an API key or token.", isOn: $clipboardEnabled)
            ToggleRow(symbol: "bolt.fill", title: "Charging and low battery alerts", detail: "A short note in the notch when you plug in or drop to 20% and 10%.", isOn: $batteryAlerts)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var calendarDetail: String {
        switch calendar.access {
        case .granted: return "Shows today's events and counts down to video calls, with a Join button."
        case .denied: return "Calendar access is off. Allow it in System Settings, Privacy & Security, Calendars."
        case .notDetermined: return "Shows the rest of today's events. macOS will ask for access."
        }
    }
}

private struct ControlsStep: View {
    @ObservedObject var bluetooth: BluetoothService
    @AppStorage(Prefs.Key.volumeHUD) private var volumeHUD = false
    @AppStorage(Prefs.Key.eyeBreaks) private var eyeBreaks = false
    @AppStorage(Prefs.Key.bluetoothEnabled) private var bluetoothEnabled = false
    @AppStorage(Prefs.Key.snapEnabled) private var snapEnabled = false
    @AppStorage(Prefs.Extra.agentsEnabled) private var agentsEnabled = false
    @State private var trusted = WindowSnapper.isTrusted
    @State private var hooksInstalled = ClaudeHooksInstaller.isInstalled
    @State private var showHooks = false

    private var agentsDetail: String {
        hooksInstalled
            ? "Connected. Requests show on the display you're using."
            : "Only for people who use Claude Code, Anthropic's coding tool. Answer its requests from the notch. Nothing changes until you review and connect it."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "switch.2", title: "Handy tools", subtitle: "Off until you turn them on. macOS asks for any permission when you do.")
            ToggleRow(symbol: "speaker.wave.2.fill", title: "Volume in the notch", detail: "Shows the volume level in the notch when you change it. No permission needed.", isOn: $volumeHUD)
            ToggleRow(symbol: "eye.fill", title: "Eye breaks", detail: "Every 20 minutes at your Mac, a 20 second reminder to look 20 feet away.", isOn: $eyeBreaks)
            ToggleRow(symbol: "dot.radiowaves.left.and.right", title: "Bluetooth quick connect", detail: "Connect paired devices from the notch and see when they connect. macOS asks for Bluetooth access.", isOn: $bluetoothEnabled)
                .onChange(of: bluetoothEnabled) { enabled in
                    if enabled { bluetooth.start() } else { bluetooth.stop() }
                }
            ToggleRow(symbol: "rectangle.split.3x1.fill", title: "Snap windows", detail: snapDetail, isOn: $snapEnabled)
                .onChange(of: snapEnabled) { enabled in
                    if enabled && !WindowSnapper.isTrusted { WindowSnapper.requestAccess() }
                }
            ToggleRow(symbol: "chevron.left.forwardslash.chevron.right", title: "Claude Code", detail: agentsDetail, isOn: $agentsEnabled)
            if agentsEnabled && !hooksInstalled {
                Button("Review and Connect…") { showHooks = true }
                    .buttonStyle(OnboardingButtonStyle(prominent: false))
                    .padding(.leading, 34)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showHooks) {
            HookPreview(onInstall: {
                showHooks = false
                _ = try? ClaudeHooksInstaller.install()
                hooksInstalled = ClaudeHooksInstaller.isInstalled
            }, onCancel: { showHooks = false })
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            trusted = WindowSnapper.isTrusted
        }
    }

    private var snapDetail: String {
        let keys = "Control-Option with arrows for halves and full screen, D F G for thirds."
        if !snapEnabled { return keys + " Needs Accessibility permission." }
        return trusted ? keys + " Accessibility is allowed." : keys + " Allow GoldenNotch in System Settings, Privacy & Security, Accessibility."
    }
}

private struct BuddyStep: View {
    @ObservedObject var buddy: BuddyController
    @AppStorage(Prefs.Key.buddyEnabled) private var enabled = false
    @State private var keyDraft = ""
    @State private var voiceAllowed = SpeechInput.hasPermissions
    @State private var screenAllowed = CGPreflightScreenCaptureAccess()
    @AppStorage(Prefs.Key.circleSearch) private var circleSearch = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StepHeader(symbol: "sparkles", title: "Buddy, powered by Claude", subtitle: "Hold Control and Option and ask about anything on your screen. Claude answers in the notch and can point at the right button. Buddy is optional. Everything else works without it. Only holding Control and Option by themselves starts it. Shortcuts like Control-Option-N never do.")
            Text("Sent to Anthropic only when you ask: your question as text, a screenshot of the screen under your pointer (or just the area you circled), and the recent chat. Your voice never leaves your Mac.")
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Turn on Buddy").font(.system(size: 13, weight: .semibold))
                Spacer()
                Toggle("", isOn: $enabled)
                    .toggleStyle(NotchSwitchStyle(size: CGSize(width: 36, height: 22)))
                    .labelsHidden()
            }
            .onChange(of: enabled) { _ in buddy.updateHotKey() }

            if enabled {
                if !buddy.hasAPIKey {
                    HStack(alignment: .top, spacing: 12) {
                        Text(BuddyCopy.keyExplainer)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Get a Key") { NSWorkspace.shared.open(BuddyCopy.keysURL) }
                            .buttonStyle(OnboardingButtonStyle(prominent: false))
                    }
                }
                HStack(spacing: 10) {
                    PermissionBadge(done: buddy.hasAPIKey)
                    if buddy.hasAPIKey {
                        Text("API key saved in your Keychain").font(.system(size: 13))
                    } else {
                        SecureField("Paste your Claude API key (sk-ant-...)", text: $keyDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(saveKey)
                        Button("Save", action: saveKey)
                            .buttonStyle(OnboardingButtonStyle(prominent: false))
                    }
                }
                HStack(spacing: 10) {
                    PermissionBadge(done: voiceAllowed)
                    Text("Microphone and speech recognition (on-device)").font(.system(size: 13))
                    Spacer()
                    if !voiceAllowed {
                        Button("Allow") {
                            SpeechInput.requestPermissions { granted in
                                Task { @MainActor in voiceAllowed = granted }
                            }
                        }
                        .buttonStyle(OnboardingButtonStyle(prominent: false))
                    }
                }
                HStack(spacing: 10) {
                    PermissionBadge(done: screenAllowed)
                    Text("Screen Recording, used only when you ask").font(.system(size: 13))
                    Spacer()
                    if !screenAllowed {
                        Button("Allow") {
                            CGRequestScreenCaptureAccess()
                            screenAllowed = CGPreflightScreenCaptureAccess()
                        }
                        .buttonStyle(OnboardingButtonStyle(prominent: false))
                    }
                }
                HStack(spacing: 10) {
                    Image(systemName: "lasso")
                        .foregroundStyle(Color.white.opacity(0.6))
                    Text("Circle to search: hold Control-Option-Command, then draw around anything").font(.system(size: 13))
                    Spacer()
                    Toggle("", isOn: $circleSearch)
                        .toggleStyle(NotchSwitchStyle(size: CGSize(width: 36, height: 22)))
                        .labelsHidden()
                }
                Text("If you just allowed Screen Recording, macOS may ask you to quit and reopen GoldenNotch.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            voiceAllowed = SpeechInput.hasPermissions
            screenAllowed = CGPreflightScreenCaptureAccess()
        }
    }

    private func saveKey() {
        let key = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if Keychain.save(key, account: Keychain.apiKeyAccount) {
            keyDraft = ""
            buddy.refreshKeyState()
        }
    }
}

private struct DoneStep: View {
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var open = false

    var body: some View {
        VStack(spacing: 20) {
            NotchDemo(open: open)
                .frame(height: 130)
                .onAppear {
                    withAnimation(Motion.spring(response: 0.6, dampingFraction: 0.75).delay(0.3)) { open = true }
                }
            Text("You're all set")
                .font(.system(size: 28, weight: .bold, design: .rounded))
            Text("Move your pointer to the notch to try it. Drag a file up there to put it on the shelf.")
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.white.opacity(0.75))
            Tip(symbol: "text.aligncenter", text: "Write a note, then press Control-Option-P to read it under your camera.")
                .fixedSize()
            HStack(spacing: 10) {
                Text("Open GoldenNotch when I log in").font(.system(size: 13))
                Toggle("", isOn: $launchAtLogin)
                    .toggleStyle(NotchSwitchStyle(size: CGSize(width: 36, height: 22)))
                    .labelsHidden()
            }
                .onChange(of: launchAtLogin) { enabled in
                    if enabled {
                        try? SMAppService.mainApp.register()
                    } else {
                        try? SMAppService.mainApp.unregister()
                    }
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }
        }
    }
}

// MARK: Pieces

/// A little animated notch that opens to show the panel.
/// A small picture of the notch opening into the Home panel, drawn with shapes so it never shows real data.
private struct NotchDemo: View {
    var open: Bool

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.42, green: 0.30, blue: 0.62), Color(red: 0.86, green: 0.48, blue: 0.42), Color(red: 0.35, green: 0.50, blue: 0.95)],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )
            .frame(width: 440, height: 160)

            NotchShape(topRadius: open ? 9 : 4, bottomRadius: open ? 20 : 7)
                .fill(Color.black)
                .frame(width: open ? 380 : 96, height: open ? 96 : 14)
                .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 10, y: 6)
                .overlay(alignment: .bottom) {
                    if open {
                        HStack(spacing: 6) {
                            miniCard {
                                HStack(spacing: 7) {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.66, blue: 0.4), Color(red: 0.85, green: 0.3, blue: 0.5), Color(red: 0.2, green: 0.12, blue: 0.4)], startPoint: .top, endPoint: .bottom))
                                        .frame(width: 34, height: 34)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Capsule().fill(Color.white.opacity(0.85)).frame(width: 46, height: 5)
                                        Capsule().fill(Color.white.opacity(0.4)).frame(width: 32, height: 4)
                                        Capsule().fill(Color(red: 1, green: 0.45, blue: 0.55)).frame(width: 40, height: 3)
                                    }
                                }
                            }
                            miniCard {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("64°").font(.system(size: 17, weight: .semibold, design: .rounded))
                                    Image(systemName: "cloud.sun.fill").symbolRenderingMode(.multicolor).font(.system(size: 11))
                                }
                            }
                            miniCard {
                                ZStack {
                                    Circle().stroke(Color.white.opacity(0.15), lineWidth: 3)
                                    Circle().trim(from: 0, to: 0.84)
                                        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                }
                                .frame(width: 30, height: 30)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 14)
                        .transition(.opacity)
                    }
                }
        }
        .frame(width: 440, height: 160)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
    }

    private func miniCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))
    }
}

/// Every tab icon with its name, so the row of icons at the top of the panel makes sense.
private struct TabLegend: View {
    var body: some View {
        let tabs = NotchTab.allCases
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
            ForEach(tabs) { tab in
                HStack(spacing: 8) {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 14))
                        .frame(width: 20, height: 22)
                        .foregroundStyle(Color.white.opacity(0.85))
                    (Text(tab.title).foregroundColor(Color.white.opacity(0.8))
                     + Text(tab == .buddy || tab == .agents ? " (when on)" : "").foregroundColor(Theme.secondary))
                        .font(.system(size: 12))
                        .lineLimit(1)
                }
                .frame(height: 22)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

private struct StepHeader: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 30))
                .foregroundStyle(Color.purple)
                .frame(width: 36, height: 36, alignment: .leading)
            Text(title)
                .font(.system(size: 24, weight: .bold, design: .rounded))
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Tip: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 22)
                .foregroundStyle(Color.purple)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ToggleRow: View {
    let symbol: String
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 22)
                .foregroundStyle(Color.purple)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .toggleStyle(NotchSwitchStyle(size: CGSize(width: 36, height: 22)))
                .labelsHidden()
        }
    }
}

private struct PermissionBadge: View {
    let done: Bool

    var body: some View {
        Image(systemName: done ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(done ? Color.green : Color.white.opacity(0.4))
    }
}

struct OnboardingButtonStyle: ButtonStyle {
    var prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(prominent ? Color.white : Color.white.opacity(configuration.isPressed ? 0.25 : 0.12))
            )
            .foregroundStyle(prominent ? Color.black : Color.white)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
