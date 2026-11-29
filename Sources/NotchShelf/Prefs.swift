import Foundation

/// Settings, kept in this Mac's UserDefaults only.
enum Prefs {
    enum Key {
        static let locationMode = "locationMode"
        static let units = "units"
        static let cityLabel = "cityLabel"
        static let cityLatitude = "cityLatitude"
        static let cityLongitude = "cityLongitude"
    }

    enum LocationMode: String {
        case automatic
        case city
    }

    enum Units: String {
        case fahrenheit
        case celsius
    }

    struct City {
        var label: String
        var latitude: Double
        var longitude: Double
    }

    private static var defaults: UserDefaults { .standard }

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
}
