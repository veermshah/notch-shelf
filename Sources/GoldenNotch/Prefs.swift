import Foundation

/// Settings, kept in this Mac's UserDefaults only.
enum Prefs {
    enum Key {
        static let locationMode = "locationMode"
        static let units = "units"
        static let cityLabel = "cityLabel"
        static let cityLatitude = "cityLatitude"
        static let cityLongitude = "cityLongitude"

        static let hoverDelay = "hoverDelay"
        static let haptics = "haptics"
        static let showMusic = "showMusic"
        static let batteryAlerts = "batteryAlerts"
        static let shelfRetention = "shelfRetention"
        static let clipboardEnabled = "clipboardEnabled"
        static let calendarEnabled = "calendarEnabled"
        static let eventAlerts = "eventAlerts"
        static let trackChangePeek = "trackChangePeek"
        static let quietWhenPlayerInFront = "quietWhenPlayerInFront"
        static let spotifyArtwork = "spotifyArtwork"

        static let caffeinateDisplay = "caffeinateDisplay"
        static let eyeBreaks = "eyeBreaks"
        static let volumeHUD = "volumeHUD"
        static let bluetoothEnabled = "bluetoothEnabled"
        static let bluetoothAlerts = "bluetoothAlerts"
        static let snapEnabled = "snapEnabled"
        static let snapGap = "snapGap"
        static let circleSearch = "circleSearch"

        static let buddyEnabled = "buddyEnabled"
        static let buddyModel = "buddyModel"
        static let buddySpeak = "buddySpeak"
        static let buddyVoice = "buddyVoice"
        static let buddyVoiceEngine = "buddyVoiceEngine"
        static let elevenLabsVoice = "elevenLabsVoice"
        static let buddyIncludeScreen = "buddyIncludeScreen"
        static let buddyAppContext = "buddyAppContext"
        static let buddyWindowTitle = "buddyWindowTitle"
        static let buddyReadWindow = "buddyReadWindow"
        static let buddyGuides = "buddyGuides"

        static let onboardingDone = "onboardingDone"
    }

    enum LocationMode: String {
        case automatic
        case city
    }

    enum Units: String {
        case fahrenheit
        case celsius
    }

    enum ShelfRetention: String, CaseIterable, Identifiable {
        case forever
        case day
        case week

        var id: String { rawValue }

        var title: String {
            switch self {
            case .forever: return "Until I remove them"
            case .day: return "1 day"
            case .week: return "1 week"
            }
        }

        var seconds: TimeInterval? {
            switch self {
            case .forever: return nil
            case .day: return 24 * 60 * 60
            case .week: return 7 * 24 * 60 * 60
            }
        }
    }

    struct City {
        var label: String
        var latitude: Double
        var longitude: Double
    }

    static var defaults: UserDefaults { .standard }

    static func bool(_ key: String, default value: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? value
    }

    // MARK: Weather

    static var locationMode: LocationMode {
        LocationMode(rawValue: defaults.string(forKey: Key.locationMode) ?? "") ?? .automatic
    }

    static var units: Units {
        Units(rawValue: defaults.string(forKey: Key.units) ?? "") ?? .fahrenheit
    }

    static var city: City? {
        get {
            guard let label = defaults.string(forKey: Key.cityLabel), !label.isEmpty else { return nil }
            return City(
                label: label,
                latitude: defaults.double(forKey: Key.cityLatitude),
                longitude: defaults.double(forKey: Key.cityLongitude)
            )
        }
        set {
            if let city = newValue {
                defaults.set(city.label, forKey: Key.cityLabel)
                defaults.set(city.latitude, forKey: Key.cityLatitude)
                defaults.set(city.longitude, forKey: Key.cityLongitude)
            } else {
                defaults.removeObject(forKey: Key.cityLabel)
                defaults.removeObject(forKey: Key.cityLatitude)
                defaults.removeObject(forKey: Key.cityLongitude)
            }
        }
    }

    // MARK: Notch

    /// Seconds the pointer has to rest on the notch before it opens.
    static var hoverDelay: Double {
        defaults.object(forKey: Key.hoverDelay) as? Double ?? 0.1
    }

    static var haptics: Bool { bool(Key.haptics, default: true) }
    static var showMusic: Bool { bool(Key.showMusic, default: true) }
    static var batteryAlerts: Bool { bool(Key.batteryAlerts, default: true) }

    static var shelfRetention: ShelfRetention {
        ShelfRetention(rawValue: defaults.string(forKey: Key.shelfRetention) ?? "") ?? .forever
    }

    static var clipboardEnabled: Bool { bool(Key.clipboardEnabled, default: false) }
    static var calendarEnabled: Bool { bool(Key.calendarEnabled, default: false) }

    static var eventAlerts: Bool { bool(Key.eventAlerts, default: true) }
    static var trackChangePeek: Bool { bool(Key.trackChangePeek, default: true) }
    static var quietWhenPlayerInFront: Bool { bool(Key.quietWhenPlayerInFront, default: true) }
    /// Off by default: turning it on downloads Spotify album art from Spotify's image server.
    static var spotifyArtwork: Bool { bool(Key.spotifyArtwork, default: false) }

    // MARK: Controls

    static var caffeinateDisplay: Bool { bool(Key.caffeinateDisplay, default: true) }
    static var eyeBreaks: Bool { bool(Key.eyeBreaks, default: false) }
    static var volumeHUD: Bool { bool(Key.volumeHUD, default: false) }
    static var bluetoothEnabled: Bool { bool(Key.bluetoothEnabled, default: false) }
    static var bluetoothAlerts: Bool { bool(Key.bluetoothAlerts, default: false) }
    static var snapEnabled: Bool { bool(Key.snapEnabled, default: false) }
    static var snapGap: Double { defaults.object(forKey: Key.snapGap) as? Double ?? 0 }
    static var circleSearch: Bool { bool(Key.circleSearch, default: true) }

    static var onboardingDone: Bool {
        get { bool(Key.onboardingDone, default: false) }
        set { defaults.set(newValue, forKey: Key.onboardingDone) }
    }

    // MARK: Buddy (Claude)

    static var buddyEnabled: Bool { bool(Key.buddyEnabled, default: false) }
    static var buddySpeak: Bool { bool(Key.buddySpeak, default: true) }
    /// Identifier of the voice picked in Settings; empty means the best installed one.
    static var buddyVoice: String { defaults.string(forKey: Key.buddyVoice) ?? "" }
    /// "mac" (on this Mac, free) or "elevenlabs" (your ElevenLabs key).
    static var buddyVoiceEngine: String { defaults.string(forKey: Key.buddyVoiceEngine) ?? "mac" }
    /// The ElevenLabs voice id; empty means the default one.
    static var elevenLabsVoice: String { defaults.string(forKey: Key.elevenLabsVoice) ?? "" }
    static var buddyIncludeScreen: Bool { bool(Key.buddyIncludeScreen, default: true) }
    /// Tell Claude which app and version you're using. On by default; it's what the screenshot already shows.
    static var buddyAppContext: Bool { bool(Key.buddyAppContext, default: true) }
    /// Also tell Claude the focused window's title, which can name a document or website.
    static var buddyWindowTitle: Bool { bool(Key.buddyWindowTitle, default: true) }
    /// Read the front window's controls and the app's menus through Accessibility. Off by default.
    static var buddyReadWindow: Bool { bool(Key.buddyReadWindow, default: false) }
    /// Keep a small guide per app on this Mac (menus, bundled help, steps that worked). On by default; local only.
    static var buddyGuides: Bool { bool(Key.buddyGuides, default: true) }

    static var buddyModel: String {
        let stored = defaults.string(forKey: Key.buddyModel) ?? ""
        return ClaudeAPI.models.contains(where: { $0.id == stored }) ? stored : ClaudeAPI.defaultModel
    }
}
