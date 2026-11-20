import AppKit
import CoreLocation
import Foundation
import Observation

// MARK: - Model

/// A latitude and longitude. Rounded to two decimals (about 1 km) before it
/// goes anywhere near the network.
struct WeatherCoordinate: Codable, Equatable, Sendable {
    var latitude: Double
    var longitude: Double

    var rounded: WeatherCoordinate {
        WeatherCoordinate(latitude: Self.round2(latitude), longitude: Self.round2(longitude))
    }

    private static func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}

/// A city the user typed, kept instead of asking for the location.
struct WeatherCity: Codable, Equatable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double
    var coordinate: WeatherCoordinate { WeatherCoordinate(latitude: latitude, longitude: longitude) }
}

/// What the widgets show. Temperatures are always Celsius here; the service
/// converts when it formats.
struct WeatherReport: Codable, Equatable, Sendable {
    struct Hour: Codable, Equatable, Sendable {
        var time: Date
        /// The hour of day at the place (0...23), for labels.
        var localHour: Int
        var temperature: Double
        var code: Int
        var isDay: Bool
    }

    var temperature: Double
    var code: Int
    var isDay: Bool
    var high: Double
    var low: Double
    /// The next hours, after the current one.
    var hourly: [Hour]
    /// A manually set city's name; nil when the location is used.
    var place: String?
    var fetchedAt: Date
    /// Tomorrow's range and weather, when the forecast has it (reports
    /// cached before it was kept have none).
    var tomorrow: Day? = nil

    struct Day: Codable, Equatable, Sendable {
        var high: Double
        var low: Double
        var code: Int
    }
}

// MARK: - WMO codes

/// A glyph and a short label for one weather.
struct WeatherCondition: Equatable, Sendable {
    var symbol: String
    var label: String

    /// WMO weather interpretation codes (the ones Open-Meteo returns).
    static func forCode(_ code: Int, isDay: Bool) -> WeatherCondition {
        switch code {
        case 0: WeatherCondition(symbol: isDay ? "sun.max.fill" : "moon.stars.fill", label: "Clear")
        case 1: WeatherCondition(symbol: isDay ? "sun.max.fill" : "moon.fill", label: "Mostly clear")
        case 2: WeatherCondition(symbol: isDay ? "cloud.sun.fill" : "cloud.moon.fill", label: "Partly cloudy")
        case 3: WeatherCondition(symbol: "cloud.fill", label: "Cloudy")
        case 45, 48: WeatherCondition(symbol: "cloud.fog.fill", label: "Fog")
        case 51, 53, 55: WeatherCondition(symbol: "cloud.drizzle.fill", label: "Drizzle")
        case 56, 57: WeatherCondition(symbol: "cloud.sleet.fill", label: "Freezing drizzle")
        case 61, 63: WeatherCondition(symbol: "cloud.rain.fill", label: "Rain")
        case 65: WeatherCondition(symbol: "cloud.heavyrain.fill", label: "Heavy rain")
        case 66, 67: WeatherCondition(symbol: "cloud.sleet.fill", label: "Freezing rain")
        case 71, 73, 75: WeatherCondition(symbol: "cloud.snow.fill", label: "Snow")
        case 77: WeatherCondition(symbol: "cloud.snow.fill", label: "Snow grains")
        case 80, 81: WeatherCondition(symbol: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill", label: "Showers")
        case 82: WeatherCondition(symbol: "cloud.heavyrain.fill", label: "Heavy showers")
        case 85, 86: WeatherCondition(symbol: "cloud.snow.fill", label: "Snow showers")
        case 95: WeatherCondition(symbol: "cloud.bolt.fill", label: "Thunderstorm")
        case 96, 99: WeatherCondition(symbol: "cloud.bolt.rain.fill", label: "Thunderstorm")
        default: WeatherCondition(symbol: "cloud.fill", label: "Weather")
        }
    }
}

// MARK: - Open-Meteo

/// The slice of Open-Meteo's forecast response Mochi reads.
struct OpenMeteoForecast: Decodable, Equatable, Sendable {
    struct Current: Decodable, Equatable, Sendable {
        var time: String
        var temperature_2m: Double
        var weather_code: Int
        var is_day: Int
    }
    struct Hourly: Decodable, Equatable, Sendable {
        var time: [String]
        var temperature_2m: [Double]
        var weather_code: [Int]
    }
    struct Daily: Decodable, Equatable, Sendable {
        var temperature_2m_max: [Double]
        var temperature_2m_min: [Double]
        var weather_code: [Int]?
    }
    var utc_offset_seconds: Int
    var current: Current
    var hourly: Hourly
    var daily: Daily

    enum ParseError: Error { case malformed }

    /// The report for this response. `hours` is how many hourly points follow the current hour.
    func report(place: String?, fetchedAt: Date, hours: Int = 6) throws -> WeatherReport {
        guard let high = daily.temperature_2m_max.first, let low = daily.temperature_2m_min.first,
              let now = Self.parse(current.time, offset: utc_offset_seconds)
        else { throw ParseError.malformed }
        let count = min(hourly.time.count, hourly.temperature_2m.count, hourly.weather_code.count)
        let startOfHour = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        var points: [WeatherReport.Hour] = []
        for i in 0..<count {
            guard let time = Self.parse(hourly.time[i], offset: utc_offset_seconds), time > startOfHour,
                  let hour = Self.hour(of: hourly.time[i])
            else { continue }
            points.append(.init(time: time, localHour: hour, temperature: hourly.temperature_2m[i],
                                code: hourly.weather_code[i], isDay: (6..<20).contains(hour)))
            if points.count == hours { break }
        }
        var tomorrow: WeatherReport.Day?
        if daily.temperature_2m_max.count > 1, daily.temperature_2m_min.count > 1,
           let codes = daily.weather_code, codes.count > 1 {
            tomorrow = .init(high: daily.temperature_2m_max[1], low: daily.temperature_2m_min[1], code: codes[1])
        }
        return WeatherReport(temperature: current.temperature_2m, code: current.weather_code, isDay: current.is_day == 1,
                             high: high, low: low, hourly: points, place: place, fetchedAt: fetchedAt, tomorrow: tomorrow)
    }

    /// "2026-11-19T19:30" at a UTC offset: the response's times carry none.
    static func parse(_ text: String, offset: Int) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: offset)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return formatter.date(from: text)
    }

    private static func hour(of text: String) -> Int? {
        guard let t = text.firstIndex(of: "T") else { return nil }
        return Int(text[text.index(after: t)...].prefix(2))
    }
}

struct GeocodingResponse: Decodable, Equatable, Sendable {
    struct Place: Decodable, Equatable, Sendable {
        var name: String
        var latitude: Double
        var longitude: Double
    }
    var results: [Place]?
}

/// The two Open-Meteo requests. Only documented parameters, and the
/// coordinates are rounded to two decimals here too.
enum OpenMeteo {
    static func forecastURL(_ coordinate: WeatherCoordinate) -> URL {
        let c = coordinate.rounded
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", c.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", c.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "2"),
        ]
        return parts.url!
    }

    static func geocodeURL(_ name: String) -> URL {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        parts.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "count", value: "5")]
        return parts.url!
    }
}

/// The network side, replaced in tests.
protocol WeatherFetching: Sendable {
    func forecast(at coordinate: WeatherCoordinate) async throws -> OpenMeteoForecast
    func geocode(_ name: String) async throws -> [WeatherCity]
}

struct LiveWeatherFetcher: WeatherFetching {
    struct BadResponse: Error {}

    private let session: URLSession

    init() {
        // No cookies, no cache, no identifiers: a generic user agent only.
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["User-Agent": "Mochi"]
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config)
    }

    func forecast(at coordinate: WeatherCoordinate) async throws -> OpenMeteoForecast {
        try JSONDecoder().decode(OpenMeteoForecast.self, from: try await data(OpenMeteo.forecastURL(coordinate)))
    }

    func geocode(_ name: String) async throws -> [WeatherCity] {
        let response = try JSONDecoder().decode(GeocodingResponse.self, from: try await data(OpenMeteo.geocodeURL(name)))
        return (response.results ?? []).map { WeatherCity(name: $0.name, latitude: $0.latitude, longitude: $0.longitude) }
    }

    private func data(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw BadResponse() }
        return data
    }
}

// MARK: - Location

enum LocationAuthorization: Sendable, Equatable { case notDetermined, denied, authorized }

/// The approximate location, replaced in tests.
@MainActor
protocol LocationProviding: AnyObject {
    var authorization: LocationAuthorization { get }
    /// Shows the system prompt where macOS still allows one.
    func requestAuthorization()
    /// One approximate fix.
    func currentCoordinate() async throws -> WeatherCoordinate
    var onAuthorizationChange: (() -> Void)? { get set }
}

/// `CLLocationManager` at reduced accuracy: a few kilometres is plenty for weather.
@MainActor
final class LiveLocationProvider: NSObject, LocationProviding, @preconcurrency CLLocationManagerDelegate {
    struct Unavailable: Error {}

    var onAuthorizationChange: (() -> Void)?
    private lazy var manager: CLLocationManager = {
        let m = CLLocationManager()
        m.desiredAccuracy = kCLLocationAccuracyReduced
        m.delegate = self
        return m
    }()
    private var waiting: [CheckedContinuation<WeatherCoordinate, Error>] = []

    var authorization: LocationAuthorization {
        switch manager.authorizationStatus {
        case .notDetermined: .notDetermined
        case .authorizedAlways, .authorizedWhenInUse: .authorized
        default: .denied
        }
    }

    func requestAuthorization() { manager.requestWhenInUseAuthorization() }

    func currentCoordinate() async throws -> WeatherCoordinate {
        try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { manager.requestLocation() }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { onAuthorizationChange?() }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        finish(.success(WeatherCoordinate(latitude: last.coordinate.latitude, longitude: last.coordinate.longitude)))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(.failure(error)) }

    private func finish(_ result: Result<WeatherCoordinate, Error>) {
        let all = waiting
        waiting = []
        for continuation in all { continuation.resume(with: result) }
    }
}

// MARK: - Service

/// Weather for the Weather widget and the Glance date line. It asks for the
/// location only when the user presses "Use my location" (or already allowed
/// it), and a typed city needs no permission at all. The last report is
/// cached so it shows at once on launch.
@MainActor
@Observable
final class WeatherService {
    enum State: Equatable {
        case idle, needsLocation, loading, ready(WeatherReport), failed(String)
    }

    enum UnitSetting: String, CaseIterable, Sendable {
        case system, celsius, fahrenheit
        var title: String {
            switch self {
            case .system: "System"
            case .celsius: "°C"
            case .fahrenheit: "°F"
            }
        }
    }

    enum Unit: Sendable { case celsius, fahrenheit }

    static let cityKey = "notch.weather.city"
    static let cacheKey = "notch.weather.cache"
    static let unitKey = "notch.weather.unit"
    /// How long a report stays fresh.
    static let refreshInterval: TimeInterval = 30 * 60
    static let maxBackoff: TimeInterval = 30 * 60

    private(set) var state: State = .idle
    /// The last good report; kept while a refresh runs or fails.
    private(set) var report: WeatherReport?
    private(set) var city: WeatherCity?
    private(set) var unitSetting: UnitSetting

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetcher: any WeatherFetching
    @ObservationIgnored private let locations: any LocationProviding
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let systemUnit: () -> Unit
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var retryAfter: Date?
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var active = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    init(defaults: UserDefaults = .standard,
         fetcher: any WeatherFetching = LiveWeatherFetcher(),
         locations: (any LocationProviding)? = nil,
         now: @escaping () -> Date = { Date() },
         systemUnit: @escaping () -> Unit = WeatherService.localeUnit) {
        self.defaults = defaults
        self.fetcher = fetcher
        self.locations = locations ?? LiveLocationProvider()
        self.now = now
        self.systemUnit = systemUnit
        unitSetting = UnitSetting(rawValue: defaults.string(forKey: Self.unitKey) ?? "") ?? .system
        city = defaults.data(forKey: Self.cityKey).flatMap { try? JSONDecoder().decode(WeatherCity.self, from: $0) }
        if let data = defaults.data(forKey: Self.cacheKey), let cached = try? JSONDecoder().decode(WeatherReport.self, from: data) {
            report = cached
            state = .ready(cached)
        }
        self.locations.onAuthorizationChange = { [weak self] in self?.authorizationChanged() }
    }

    isolated deinit {
        timer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    // MARK: Units

    nonisolated static func localeUnit() -> Unit {
        Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    }

    var unit: Unit {
        switch unitSetting {
        case .system: systemUnit()
        case .celsius: .celsius
        case .fahrenheit: .fahrenheit
        }
    }

    func setUnitSetting(_ setting: UnitSetting) {
        unitSetting = setting
        defaults.set(setting.rawValue, forKey: Self.unitKey)
    }

    /// A Celsius temperature in `unit`, rounded to a whole degree.
    nonisolated static func degrees(_ celsius: Double, in unit: Unit) -> Int {
        let value = unit == .fahrenheit ? celsius * 9 / 5 + 32 : celsius
        return Int(value.rounded())
    }

    /// "18°".
    func text(_ celsius: Double) -> String { "\(Self.degrees(celsius, in: unit))°" }

    /// The current temperature for Glance's date line; nil without a report.
    var glanceTemperature: String? { report.map { text($0.temperature) } }

    // MARK: Using

    /// A weather surface is showing. Starts the refresh timer, and fetches
    /// when the place is known (a city, or a location already allowed).
    /// Never shows the location prompt: only `useMyLocation()` does.
    func activate() {
        startTimers()
        refreshIfNeeded()
    }

    private func startTimers() {
        if !active {
            active = true
            timer = Timer.scheduledTimer(withTimeInterval: 5 * 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshIfNeeded() }
            }
            timer?.tolerance = 30
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshIfNeeded() }
            }
        }
    }

    var isStale: Bool {
        guard let report else { return true }
        return now().timeIntervalSince(report.fetchedAt) >= Self.refreshInterval
    }

    /// Refreshes when the report is old or missing and no back-off is running.
    func refreshIfNeeded() {
        guard active, isStale else { return }
        if let retryAfter, now() < retryAfter { return }
        Task { await refresh() }
    }

    /// "Use my location": drops a typed city, asks if macOS hasn't been asked.
    func useMyLocation() {
        startTimers()
        clearCity()
        switch locations.authorization {
        case .notDetermined: locations.requestAuthorization()
        case .denied: Self.openLocationSettings()
        case .authorized: break
        }
        Task { await refresh() }
    }

    func setCity(_ city: WeatherCity) {
        startTimers()
        self.city = city
        defaults.set(try? JSONEncoder().encode(city), forKey: Self.cityKey)
        resetBackoff()
        Task { await refresh() }
    }

    private func clearCity() {
        guard city != nil else { return }
        city = nil
        defaults.removeObject(forKey: Self.cityKey)
        resetBackoff()
    }

    func retry() {
        resetBackoff()
        Task { await refresh() }
    }

    /// The first match for a typed place, or nil when there is none.
    func lookUp(_ name: String) async throws -> WeatherCity? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try await fetcher.geocode(trimmed).first
    }

    private func resetBackoff() {
        failures = 0
        retryAfter = nil
    }

    private func authorizationChanged() {
        guard active, city == nil, locations.authorization == .authorized else { return }
        Task { await refresh() }
    }

    static func openLocationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
    }

    // MARK: Fetching

    /// One refresh: finds the place, fetches, keeps the report.
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }

        let coordinate: WeatherCoordinate
        let place: String?
        do {
            if let city {
                coordinate = city.coordinate.rounded
                place = city.name
            } else {
                switch locations.authorization {
                case .notDetermined, .denied:
                    if report == nil { state = .needsLocation }
                    return
                case .authorized:
                    if report == nil { state = .loading }
                    coordinate = try await locations.currentCoordinate().rounded
                    place = nil
                }
            }
            if report == nil { state = .loading }
            let forecast = try await fetcher.forecast(at: coordinate)
            let fresh = try forecast.report(place: place, fetchedAt: now())
            report = fresh
            state = .ready(fresh)
            defaults.set(try? JSONEncoder().encode(fresh), forKey: Self.cacheKey)
            resetBackoff()
        } catch {
            failures += 1
            retryAfter = now().addingTimeInterval(min(Self.maxBackoff, 60 * pow(2, Double(failures - 1))))
            if report == nil { state = .failed("Couldn't load the weather.") }
        }
    }
}
