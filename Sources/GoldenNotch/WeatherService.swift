import AppKit
import CoreLocation
import Foundation

/// Current weather from Open-Meteo (free, no API key, no account).
///
/// What leaves the Mac:
/// - A forecast request to api.open-meteo.com with latitude and longitude rounded to 2 decimals
///   (about 1 km) and your unit choice. Sent at launch, every 30 minutes, after wake, and on refresh.
/// - A search request to geocoding-api.open-meteo.com with the city name you type, only when you set a city.
/// Requests use an ephemeral session: no cookies, no cache, and a plain "GoldenNotch" user agent.
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Current: Equatable {
        var temperature: Double
        var high: Double?
        var low: Double?
        var code: Int
        var isDay: Bool
        var place: String
        var fetchedAt: Date
    }

    enum WeatherError: LocalizedError {
        case badResponse
        case cityNotFound

        var errorDescription: String? {
            switch self {
            case .badResponse: return "The weather service sent an unexpected response."
            case .cityNotFound: return "Couldn't find that city. Try adding the state or country."
            }
        }
    }

    @Published private(set) var current: Current?
    @Published private(set) var message: String? = "Loading weather..."

    private let session: URLSession
    private let locationManager = CLLocationManager()
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var started = false

    override init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpAdditionalHeaders = ["User-Agent": "GoldenNotch"]
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config)
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        started = true
        refresh()

        let refreshTimer = Timer(timeInterval: 30 * 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        refreshTimer.tolerance = 60
        RunLoop.main.add(refreshTimer, forMode: .common)
        timer = refreshTimer

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Give Wi-Fi a moment to reconnect after sleep.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                self?.refresh()
            }
        }
    }

    func refresh() {
        switch Prefs.locationMode {
        case .city:
            fetchForSavedCity(otherwise: "Set a city in Settings")
        case .automatic:
            requestAutomaticLocation()
        }
    }

    // MARK: Location

    private func fetchForSavedCity(otherwise message: String) {
        if let city = Prefs.city {
            fetchForecast(latitude: city.latitude, longitude: city.longitude, place: city.label)
        } else {
            current = nil
            self.message = message
        }
    }

    private func requestAutomaticLocation() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            message = "Waiting for location permission..."
            locationManager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            fetchForSavedCity(otherwise: "Location access is off. Set a city in Settings.")
        default:
            locationManager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard started, Prefs.locationMode == .automatic else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            return
        case .restricted, .denied:
            fetchForSavedCity(otherwise: "Location access is off. Set a city in Settings.")
        default:
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        fetchForecast(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            place: "Current location"
        )
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        fetchForSavedCity(otherwise: "Couldn't get your location. Set a city in Settings.")
    }

    // MARK: Network

    private func fetchForecast(latitude: Double, longitude: Double, place: String) {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "temperature_unit", value: Prefs.units.rawValue),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
        ]
        guard let url = components.url else { return }
        if current == nil { message = "Loading weather..." }

        session.dataTask(with: url) { [weak self] data, response, error in
            var forecast: ForecastResponse?
            if error == nil,
               let data,
               let http = response as? HTTPURLResponse,
               http.statusCode == 200 {
                forecast = try? JSONDecoder().decode(ForecastResponse.self, from: data)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let forecast else {
                    if self.current == nil { self.message = "Couldn't load weather" }
                    return
                }
                self.current = Current(
                    temperature: forecast.current.temperature_2m,
                    high: Self.firstValue(forecast.daily?.temperature_2m_max),
                    low: Self.firstValue(forecast.daily?.temperature_2m_min),
                    code: forecast.current.weather_code,
                    isDay: (forecast.current.is_day ?? 1) == 1,
                    place: place,
                    fetchedAt: Date()
                )
                self.message = nil
            }
        }.resume()
    }

    /// Looks up a city name with Open-Meteo's geocoding search.
    func geocode(_ name: String, completion: @escaping (Result<Prefs.City, Error>) -> Void) {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components.url else {
            completion(.failure(WeatherError.cityNotFound))
            return
        }

        session.dataTask(with: url) { data, _, error in
            let result: Result<Prefs.City, Error>
            if let error {
                result = .failure(error)
            } else if let data,
                      let decoded = try? JSONDecoder().decode(GeocodingResponse.self, from: data),
                      let first = decoded.results?.first {
                var parts = [first.name]
                if let region = first.admin1, region != first.name { parts.append(region) }
                result = .success(Prefs.City(
                    label: parts.joined(separator: ", "),
                    latitude: first.latitude,
                    longitude: first.longitude
                ))
            } else {
                result = .failure(WeatherError.cityNotFound)
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private static func firstValue(_ values: [Double?]?) -> Double? {
        guard let values, let first = values.first else { return nil }
        return first
    }
}

// MARK: Open-Meteo responses

private struct ForecastResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let weather_code: Int
        let is_day: Int?
    }

    struct Daily: Decodable {
        let temperature_2m_max: [Double?]?
        let temperature_2m_min: [Double?]?
    }

    let current: Current
    let daily: Daily?
}

private struct GeocodingResponse: Decodable {
    struct Place: Decodable {
        let name: String
        let latitude: Double
        let longitude: Double
        let admin1: String?
    }

    let results: [Place]?
}

// MARK: Weather codes (WMO codes used by Open-Meteo)

enum WeatherCode {
    static func description(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing drizzle"
        case 61: return "Light rain"
        case 63: return "Rain"
        case 65: return "Heavy rain"
        case 66, 67: return "Freezing rain"
        case 71: return "Light snow"
        case 73: return "Snow"
        case 75: return "Heavy snow"
        case 77: return "Snow grains"
        case 80, 81: return "Showers"
        case 82: return "Heavy showers"
        case 85, 86: return "Snow showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm, hail"
        default: return "Unknown"
        }
    }

    static func symbol(_ code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 66, 67, 80, 81: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

// MARK: Sample data for rendered screenshots

extension WeatherService {
    func preview(_ sample: Current) {
        current = sample
        message = nil
    }
}
