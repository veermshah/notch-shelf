import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var weather: WeatherService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var buddy: BuddyController
    let dataFolder: URL
    var onShelfRetentionChange: () -> Void

    // Weather
    @AppStorage(Prefs.Key.locationMode) private var locationMode = Prefs.LocationMode.automatic.rawValue
    @AppStorage(Prefs.Key.units) private var units = Prefs.Units.fahrenheit.rawValue
    @AppStorage(Prefs.Key.cityLabel) private var cityLabel = ""

    // Notch
    @AppStorage(Prefs.Key.hoverDelay) private var hoverDelay = 0.1
    @AppStorage(Prefs.Key.haptics) private var haptics = true
    @AppStorage(Prefs.Key.showMusic) private var showMusic = true
    @AppStorage(Prefs.Key.batteryAlerts) private var batteryAlerts = true
    @AppStorage(Prefs.Key.shelfRetention) private var shelfRetention = Prefs.ShelfRetention.forever.rawValue
    @AppStorage(Prefs.Key.clipboardEnabled) private var clipboardEnabled = false
    @AppStorage(Prefs.Key.calendarEnabled) private var calendarEnabled = false

    // Buddy
    @AppStorage(Prefs.Key.buddyEnabled) private var buddyEnabled = false
    @AppStorage(Prefs.Key.buddyModel) private var buddyModel = ClaudeAPI.defaultModel
    @AppStorage(Prefs.Key.buddySpeak) private var buddySpeak = true
    @AppStorage(Prefs.Key.buddyIncludeScreen) private var buddyIncludeScreen = true

    @State private var cityQuery = ""
    @State private var isLookingUp = false
    @State private var lookupMessage: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var apiKeyDraft = ""
    @State private var keyMessage: String?

    var body: some View {
        Form {
            weatherSection
            notchSection
            buddySection
            generalSection
            privacySection
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 680)
    }

    // MARK: Sections

    private var weatherSection: some View {
        Section("Weather") {
            Picker("Location", selection: $locationMode) {
                Text("Use this Mac's location").tag(Prefs.LocationMode.automatic.rawValue)
                Text("Use a city").tag(Prefs.LocationMode.city.rawValue)
            }
            .onChange(of: locationMode) { _ in weather.refresh() }

            HStack {
                TextField("City", text: $cityQuery, prompt: Text("e.g. Dallas, Texas"))
                    .onSubmit(lookUpCity)
                Button(isLookingUp ? "Looking up..." : "Set City", action: lookUpCity)
                    .disabled(isLookingUp || cityQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !cityLabel.isEmpty {
                Text("Saved city: \(cityLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let lookupMessage {
                Text(lookupMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Units", selection: $units) {
                Text("°F").tag(Prefs.Units.fahrenheit.rawValue)
                Text("°C").tag(Prefs.Units.celsius.rawValue)
            }
            .pickerStyle(.segmented)
            .onChange(of: units) { _ in weather.refresh() }
        }
    }

    private var notchSection: some View {
        Section("Notch") {
            VStack(alignment: .leading) {
                Slider(value: $hoverDelay, in: 0...0.6, step: 0.05) {
                    Text("Open after hovering")
                }
                Text(hoverDelay < 0.01 ? "Opens right away" : String(format: "Opens after %.2f seconds", hoverDelay))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle("Haptic tap when it opens (trackpad)", isOn: $haptics)
            Toggle("Show what's playing in Music or Spotify", isOn: $showMusic)
            Toggle("Show charging and low battery alerts", isOn: $batteryAlerts)
            Picker("Keep shelf files", selection: $shelfRetention) {
                ForEach(Prefs.ShelfRetention.allCases) { option in
                    Text(option.title).tag(option.rawValue)
                }
            }
            .onChange(of: shelfRetention) { _ in onShelfRetentionChange() }
            Toggle("Clipboard history (memory only)", isOn: $clipboardEnabled)
            Toggle("Show today's calendar events", isOn: $calendarEnabled)
                .onChange(of: calendarEnabled) { enabled in
                    if enabled { calendar.enable() } else { calendar.refresh() }
                }
            Text("Shortcut: Control-Option-N opens or closes the panel.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var buddySection: some View {
        Section("Buddy (Claude)") {
            Toggle("Turn on Buddy", isOn: $buddyEnabled)
                .onChange(of: buddyEnabled) { _ in buddy.updateHotKey() }

            if buddy.hasAPIKey {
                HStack {
                    Label("API key saved in your Keychain", systemImage: "key.fill")
                    Spacer()
                    Button("Remove Key") {
                        Keychain.delete(account: Keychain.apiKeyAccount)
                        buddy.refreshKeyState()
                        keyMessage = nil
                    }
                }
            } else {
                HStack {
                    SecureField("Claude API key", text: $apiKeyDraft, prompt: Text("sk-ant-..."))
                        .onSubmit(saveKey)
                    Button("Save Key", action: saveKey)
                        .disabled(apiKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let keyMessage {
                Text(keyMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Model", selection: $buddyModel) {
                ForEach(ClaudeAPI.models) { option in
                    Text(option.name).tag(option.id)
                }
            }
            Toggle("Let Claude see the screen under your pointer", isOn: $buddyIncludeScreen)
            Toggle("Read answers aloud (on-device voice)", isOn: $buddySpeak)
            Text("Hold Control-Option-Space to talk, let go to ask. Or type in the Buddy tab. Each question is billed to your Anthropic API account.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var generalSection: some View {
        Section("General") {
            Toggle("Open at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin, perform: setLaunchAtLogin)
            if let loginError {
                Text(loginError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Button("Show Shelf Data in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([dataFolder])
            }
        }
    }

    private var privacySection: some View {
        Section("Privacy") {
            Text("Everything stays on this Mac except two things. Weather asks Open-Meteo for the forecast with your location rounded to about 1 km (and the city name you type, when you set one). Buddy, only if you turn it on, sends your question, a screenshot of the screen under your pointer and the recent chat to Anthropic when you ask something. Your voice is transcribed on this Mac. No accounts, analytics or tracking.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Actions

    private func saveKey() {
        let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if Keychain.save(key, account: Keychain.apiKeyAccount) {
            apiKeyDraft = ""
            keyMessage = "Saved. It never leaves this Mac except in requests to Anthropic."
            buddy.refreshKeyState()
        } else {
            keyMessage = "Couldn't save the key to the Keychain."
        }
    }

    private func lookUpCity() {
        let query = cityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isLookingUp else { return }
        isLookingUp = true
        lookupMessage = nil
        weather.geocode(query) { result in
            isLookingUp = false
            switch result {
            case .success(let city):
                Prefs.city = city
                cityLabel = city.label
                cityQuery = ""
                locationMode = Prefs.LocationMode.city.rawValue
                weather.refresh()
            case .failure(let error):
                lookupMessage = error.localizedDescription
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let isEnabled = SMAppService.mainApp.status == .enabled
        guard enabled != isEnabled else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
