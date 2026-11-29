import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var weather: WeatherService
    let dataFolder: URL

    @AppStorage(Prefs.Key.locationMode) private var locationMode = Prefs.LocationMode.automatic.rawValue
    @AppStorage(Prefs.Key.units) private var units = Prefs.Units.fahrenheit.rawValue
    @AppStorage(Prefs.Key.cityLabel) private var cityLabel = ""

    @State private var cityQuery = ""
    @State private var isLookingUp = false
    @State private var lookupMessage: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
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

            Section("Privacy") {
                Text("Everything stays on this Mac. The only network requests go to Open-Meteo: the forecast (with your location rounded to about 1 km) and, when you set one, the city name you type. No accounts, analytics or tracking. The shelf only stores references to your files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(.vertical, 8)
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
