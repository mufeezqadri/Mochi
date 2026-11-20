import AppKit
import SwiftUI
import Testing
@testable import Mochi

// A trimmed real response for 51.5, -0.12 (London), fetched from Open-Meteo.
private let forecastJSON = """
{"utc_offset_seconds": 0, "timezone": "Europe/London", "timezone_abbreviation": "GMT", "current": {"time": "2026-11-19T19:30", "interval": 900, "temperature_2m": 8.8, "weather_code": 3, "is_day": 0}, "hourly": {"time": ["2026-11-19T18:00", "2026-11-19T19:00", "2026-11-19T20:00", "2026-11-19T21:00", "2026-11-19T22:00", "2026-11-19T23:00", "2026-11-20T00:00", "2026-11-20T01:00", "2026-11-20T02:00", "2026-11-20T03:00"], "temperature_2m": [9.7, 8.9, 8.7, 8.3, 8.0, 8.0, 8.1, 8.2, 8.2, 8.1], "weather_code": [3, 3, 3, 51, 53, 51, 51, 3, 3, 3]}, "daily": {"time": ["2026-11-19", "2026-11-20"], "temperature_2m_max": [10.2, 9.5], "temperature_2m_min": [6.4, 5.5], "weather_code": [63, 51]}}
"""

private let geocodeJSON = """
{"results":[{"id":2643743,"name":"London","latitude":51.50853,"longitude":-0.12574,"country":"United Kingdom","admin1":"England"}],"generationtime_ms":0.08}
"""

private func decodeForecast() throws -> OpenMeteoForecast {
    try JSONDecoder().decode(OpenMeteoForecast.self, from: Data(forecastJSON.utf8))
}

private func sampleReport(at date: Date = Date(timeIntervalSinceReferenceDate: 800_000_000), place: String? = nil,
                          temperature: Double = 8.8) throws -> WeatherReport {
    var report = try decodeForecast().report(place: place, fetchedAt: date)
    report.temperature = temperature
    return report
}

private final class FakeFetcher: WeatherFetching, @unchecked Sendable {
    var forecasts: [WeatherCoordinate] = []
    var geocodes: [String] = []
    var fail = false
    var cities: [WeatherCity] = [WeatherCity(name: "Paris", latitude: 48.85, longitude: 2.35)]
    struct Down: Error {}

    func forecast(at coordinate: WeatherCoordinate) async throws -> OpenMeteoForecast {
        forecasts.append(coordinate)
        if fail { throw Down() }
        return try decodeForecast()
    }

    func geocode(_ name: String) async throws -> [WeatherCity] {
        geocodes.append(name)
        return cities
    }
}

@MainActor
private final class FakeLocations: LocationProviding {
    var authorization: LocationAuthorization
    var coordinate = WeatherCoordinate(latitude: 51.50853, longitude: -0.12574)
    var asked = 0
    var fixes = 0
    var onAuthorizationChange: (() -> Void)?

    init(_ authorization: LocationAuthorization = .authorized) { self.authorization = authorization }
    func requestAuthorization() { asked += 1 }
    func currentCoordinate() async throws -> WeatherCoordinate { fixes += 1; return coordinate }
}

@MainActor
private struct Fixture {
    let scratch = ScratchDefaults()
    let fetcher = FakeFetcher()
    let locations: FakeLocations
    let clock = TestClock()
    let service: WeatherService

    init(authorization: LocationAuthorization = .authorized, prepare: (UserDefaults) -> Void = { _ in },
         systemUnit: WeatherService.Unit = .celsius) {
        locations = FakeLocations(authorization)
        prepare(scratch.defaults)
        let clock = clock
        service = WeatherService(defaults: scratch.defaults, fetcher: fetcher, locations: locations,
                                 now: { clock.now }, systemUnit: { systemUnit })
    }
}

@Suite("WMO codes") struct WeatherCodeTests {
    @Test(arguments: [
        (0, true, "sun.max.fill", "Clear"), (0, false, "moon.stars.fill", "Clear"),
        (1, true, "sun.max.fill", "Mostly clear"), (1, false, "moon.fill", "Mostly clear"),
        (2, true, "cloud.sun.fill", "Partly cloudy"), (2, false, "cloud.moon.fill", "Partly cloudy"),
        (3, true, "cloud.fill", "Cloudy"), (3, false, "cloud.fill", "Cloudy"),
        (45, true, "cloud.fog.fill", "Fog"), (48, false, "cloud.fog.fill", "Fog"),
        (51, true, "cloud.drizzle.fill", "Drizzle"), (55, false, "cloud.drizzle.fill", "Drizzle"),
        (56, true, "cloud.sleet.fill", "Freezing drizzle"),
        (61, true, "cloud.rain.fill", "Rain"), (63, false, "cloud.rain.fill", "Rain"),
        (65, true, "cloud.heavyrain.fill", "Heavy rain"),
        (67, true, "cloud.sleet.fill", "Freezing rain"),
        (71, true, "cloud.snow.fill", "Snow"), (75, false, "cloud.snow.fill", "Snow"), (77, true, "cloud.snow.fill", "Snow grains"),
        (80, true, "cloud.sun.rain.fill", "Showers"), (81, false, "cloud.moon.rain.fill", "Showers"),
        (82, true, "cloud.heavyrain.fill", "Heavy showers"),
        (85, true, "cloud.snow.fill", "Snow showers"),
        (95, true, "cloud.bolt.fill", "Thunderstorm"), (96, false, "cloud.bolt.rain.fill", "Thunderstorm"),
        (99, true, "cloud.bolt.rain.fill", "Thunderstorm"),
        (1234, true, "cloud.fill", "Weather"),
    ])
    func mapsCodes(code: Int, isDay: Bool, symbol: String, label: String) {
        #expect(WeatherCondition.forCode(code, isDay: isDay) == WeatherCondition(symbol: symbol, label: label))
    }

    @Test func everySymbolExists() {
        let codes = [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99, 500]
        for code in codes {
            for day in [true, false] {
                let symbol = WeatherCondition.forCode(code, isDay: day).symbol
                #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol) for \(code)")
            }
        }
    }
}

@Suite("Open-Meteo") struct OpenMeteoTests {
    @Test func decodesTheCannedResponse() throws {
        let forecast = try decodeForecast()
        let report = try forecast.report(place: nil, fetchedAt: Date(timeIntervalSinceReferenceDate: 1))
        #expect(report.temperature == 8.8)
        #expect(report.code == 3)
        #expect(report.isDay == false)
        #expect(report.high == 10.2)
        #expect(report.low == 6.4)
        // The next six hours after the current 19:00 hour.
        #expect(report.hourly.map(\.localHour) == [20, 21, 22, 23, 0, 1])
        #expect(report.hourly.map(\.temperature) == [8.7, 8.3, 8.0, 8.0, 8.1, 8.2])
        #expect(report.hourly.map(\.code) == [3, 51, 53, 51, 51, 3])
        #expect(report.hourly.map(\.isDay) == [false, false, false, false, false, false])
        #expect(report.hourly[0].time.timeIntervalSince(report.hourly[1].time) == -3600)
        // Tomorrow, for the Large widget.
        #expect(report.tomorrow == WeatherReport.Day(high: 9.5, low: 5.5, code: 51))
    }

    /// A one-day response, or a report cached before tomorrow was kept,
    /// has no tomorrow rather than failing.
    @Test func tomorrowIsOptional() throws {
        let oneDay = forecastJSON.replacingOccurrences(of: "\"temperature_2m_max\": [10.2, 9.5], \"temperature_2m_min\": [6.4, 5.5], \"weather_code\": [63, 51]",
                                                       with: "\"temperature_2m_max\": [10.2], \"temperature_2m_min\": [6.4]")
        let forecast = try JSONDecoder().decode(OpenMeteoForecast.self, from: Data(oneDay.utf8))
        #expect(try forecast.report(place: nil, fetchedAt: .now).tomorrow == nil)
        var cached = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try sampleReport())) as! [String: Any]
        cached["tomorrow"] = nil
        let old = try JSONDecoder().decode(WeatherReport.self, from: JSONSerialization.data(withJSONObject: cached))
        #expect(old.tomorrow == nil)
    }

    @Test func decodesGeocoding() throws {
        let response = try JSONDecoder().decode(GeocodingResponse.self, from: Data(geocodeJSON.utf8))
        #expect(response.results?.first?.name == "London")
        let empty = try JSONDecoder().decode(GeocodingResponse.self, from: Data(#"{"generationtime_ms":0.1}"#.utf8))
        #expect(empty.results == nil)
    }

    @Test func malformedResponseThrows() throws {
        var forecast = try decodeForecast()
        forecast.daily.temperature_2m_max = []
        #expect(throws: OpenMeteoForecast.ParseError.self) { try forecast.report(place: nil, fetchedAt: .now) }
    }

    @Test func requestRoundsCoordinatesAndSendsOnlyDocumentedParameters() throws {
        let url = OpenMeteo.forecastURL(WeatherCoordinate(latitude: 51.508539, longitude: -0.125741))
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.host == "api.open-meteo.com")
        let items = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items["latitude"] == "51.51")
        #expect(items["longitude"] == "-0.13")
        #expect(Set(items.keys) == ["latitude", "longitude", "current", "hourly", "daily", "timezone", "forecast_days"])
        #expect(items["current"] == "temperature_2m,weather_code,is_day")
        #expect(items["forecast_days"] == "2")
        #expect(!url.absoluteString.contains("51.508"))
    }

    @Test func coordinatesRoundToTwoDecimals() {
        let c = WeatherCoordinate(latitude: 37.774929, longitude: -122.419416).rounded
        #expect(c == WeatherCoordinate(latitude: 37.77, longitude: -122.42))
    }

    @Test func geocodeRequestHasOnlyTheNameAndCount() throws {
        let parts = try #require(URLComponents(url: OpenMeteo.geocodeURL("São Paulo"), resolvingAgainstBaseURL: false))
        #expect(Set((parts.queryItems ?? []).map(\.name)) == ["name", "count"])
        #expect(parts.queryItems?.first { $0.name == "name" }?.value == "São Paulo")
    }
}

@MainActor
@Suite("Weather service") struct WeatherServiceTests {
    @Test func cachedReportShowsImmediately() throws {
        let cached = try sampleReport(temperature: 21.4)
        let f = Fixture { $0.set(try! JSONEncoder().encode(cached), forKey: WeatherService.cacheKey) }
        defer { f.scratch.tearDown() }
        #expect(f.service.state == .ready(cached))
        #expect(f.service.glanceTemperature == "21°")
        #expect(f.fetcher.forecasts.isEmpty)
    }

    @Test func noReportMeansNoGlanceTemperature() {
        let f = Fixture(); defer { f.scratch.tearDown() }
        #expect(f.service.state == .idle)
        #expect(f.service.glanceTemperature == nil)
    }

    @Test func refreshWithLocationRoundsAndCaches() async {
        let f = Fixture(); defer { f.scratch.tearDown() }
        await f.service.refresh()
        #expect(f.fetcher.forecasts == [WeatherCoordinate(latitude: 51.51, longitude: -0.13)])
        guard case .ready(let report) = f.service.state else { Issue.record("not ready"); return }
        #expect(report.place == nil)
        #expect(report.fetchedAt == f.clock.now)
        #expect(f.scratch.defaults.data(forKey: WeatherService.cacheKey) != nil)
        // A second service over the same defaults starts from the cache.
        let again = WeatherService(defaults: f.scratch.defaults, fetcher: f.fetcher, locations: f.locations)
        #expect(again.report == report)
    }

    @Test func withoutPermissionItNeedsLocationAndNeverPrompts() async {
        let f = Fixture(authorization: .notDetermined); defer { f.scratch.tearDown() }
        f.service.activate()
        await f.service.refresh()
        #expect(f.service.state == .needsLocation)
        #expect(f.locations.asked == 0)
        #expect(f.locations.fixes == 0)
        #expect(f.fetcher.forecasts.isEmpty)
    }

    @Test func useMyLocationAsksWhenNotDetermined() async {
        let f = Fixture(authorization: .notDetermined); defer { f.scratch.tearDown() }
        f.service.useMyLocation()
        #expect(f.locations.asked == 1)
    }

    @Test func grantingPermissionFetches() async {
        let f = Fixture(authorization: .notDetermined); defer { f.scratch.tearDown() }
        f.service.activate()
        await f.service.refresh()
        f.locations.authorization = .authorized
        f.locations.onAuthorizationChange?()
        let ok = await waitUntil { f.service.report != nil }
        #expect(ok)
    }

    @Test func manualCityOverridesLocationAndNeedsNoPermission() async {
        let f = Fixture(authorization: .denied, prepare: {
            $0.set(try! JSONEncoder().encode(WeatherCity(name: "Paris", latitude: 48.8566, longitude: 2.3522)), forKey: WeatherService.cityKey)
        })
        defer { f.scratch.tearDown() }
        await f.service.refresh()
        #expect(f.locations.fixes == 0)
        #expect(f.fetcher.forecasts == [WeatherCoordinate(latitude: 48.86, longitude: 2.35)])
        #expect(f.service.report?.place == "Paris")
    }

    @Test func settingACityIsRememberedAndUseMyLocationClearsIt() async {
        let f = Fixture(); defer { f.scratch.tearDown() }
        f.service.setCity(WeatherCity(name: "Oslo", latitude: 59.9139, longitude: 10.7522))
        #expect(await waitUntil { f.service.report?.place == "Oslo" })
        #expect(f.scratch.defaults.data(forKey: WeatherService.cityKey) != nil)
        f.service.useMyLocation()
        #expect(f.service.city == nil)
        #expect(f.scratch.defaults.data(forKey: WeatherService.cityKey) == nil)
        #expect(await waitUntil { f.service.report?.place == nil })
    }

    @Test func lookUpTakesTheFirstResult() async throws {
        let f = Fixture(); defer { f.scratch.tearDown() }
        f.fetcher.cities = [WeatherCity(name: "Paris", latitude: 48.85, longitude: 2.35),
                            WeatherCity(name: "Paris", latitude: 33.66, longitude: -95.55)]
        let city = try await f.service.lookUp("  Paris ")
        #expect(city?.latitude == 48.85)
        #expect(f.fetcher.geocodes == ["Paris"])
        #expect(try await f.service.lookUp("   ") == nil)
        f.fetcher.cities = []
        #expect(try await f.service.lookUp("Nowhere") == nil)
    }

    @Test func failureThenRetry() async {
        let f = Fixture(); defer { f.scratch.tearDown() }
        f.fetcher.fail = true
        await f.service.refresh()
        guard case .failed = f.service.state else { Issue.record("expected failed, got \(f.service.state)"); return }
        f.fetcher.fail = false
        f.service.retry()
        #expect(await waitUntil { f.service.report != nil })
        guard case .ready = f.service.state else { Issue.record("expected ready"); return }
    }

    @Test func failureKeepsTheOldReport() async throws {
        let cached = try sampleReport(at: Date(timeIntervalSinceReferenceDate: 0))
        let f = Fixture { $0.set(try! JSONEncoder().encode(cached), forKey: WeatherService.cacheKey) }
        defer { f.scratch.tearDown() }
        f.fetcher.fail = true
        await f.service.refresh()
        #expect(f.service.state == .ready(cached))
        #expect(f.service.glanceTemperature != nil)
    }

    @Test func refreshIntervalAndBackoff() async {
        let f = Fixture(); defer { f.scratch.tearDown() }
        #expect(f.service.isStale)
        await f.service.refresh()
        #expect(!f.service.isStale)
        f.clock.advance(WeatherService.refreshInterval - 1)
        #expect(!f.service.isStale)
        f.clock.advance(1)
        #expect(f.service.isStale)

        // A failure backs off: nothing retries until the delay has passed.
        f.fetcher.fail = true
        await f.service.refresh()
        let attempts = f.fetcher.forecasts.count
        f.service.activate()
        await Task.yield()
        #expect(f.fetcher.forecasts.count == attempts)
        f.clock.advance(61)
        f.fetcher.fail = false
        f.service.refreshIfNeeded()
        #expect(await waitUntil { !f.service.isStale })
        #expect(f.fetcher.forecasts.count == attempts + 1)
    }

    @Test func unitsFollowTheSystemUnlessOverridden() {
        let f = Fixture(systemUnit: .fahrenheit); defer { f.scratch.tearDown() }
        #expect(f.service.unitSetting == .system)
        #expect(f.service.unit == .fahrenheit)
        #expect(f.service.text(0) == "32°")
        f.service.setUnitSetting(.celsius)
        #expect(f.service.unit == .celsius)
        #expect(f.service.text(0) == "0°")
        #expect(f.scratch.defaults.string(forKey: WeatherService.unitKey) == "celsius")
        f.service.setUnitSetting(.fahrenheit)
        #expect(f.service.text(100) == "212°")
        let reloaded = WeatherService(defaults: f.scratch.defaults, fetcher: f.fetcher, locations: f.locations)
        #expect(reloaded.unitSetting == .fahrenheit)
    }

    @Test func degreesRound() {
        #expect(WeatherService.degrees(8.8, in: .celsius) == 9)
        #expect(WeatherService.degrees(-0.3, in: .celsius) == 0)
        #expect(WeatherService.degrees(-5.4, in: .celsius) == -5)
        #expect(WeatherService.degrees(21.5, in: .fahrenheit) == 71)
    }

    @Test func glanceDateLineShowsTemperatureOnlyWithAReport() {
        let date = Date(timeIntervalSinceReferenceDate: 790_000_000)
        let locale = Locale(identifier: "en_US")
        let plain = GlanceWidget.dateLine(date, temperature: nil, locale: locale)
        #expect(plain == GlanceWidget.compactDate(date, locale: locale))
        #expect(GlanceWidget.dateLine(date, temperature: "18°", locale: locale) == plain + " · 18°")

        let f = Fixture(); defer { f.scratch.tearDown() }
        #expect(f.service.glanceTemperature == nil)
    }

    @Test func glanceTemperatureAppearsAfterARefresh() async {
        let f = Fixture(); defer { f.scratch.tearDown() }
        await f.service.refresh()
        #expect(f.service.glanceTemperature == "9°")
    }

    @Test func hourLabels() {
        #expect(WeatherFace.hourLabel(0, twelveHour: true) == "12a")
        #expect(WeatherFace.hourLabel(15, twelveHour: true) == "3p")
        #expect(WeatherFace.hourLabel(12, twelveHour: true) == "12p")
        #expect(WeatherFace.hourLabel(7, twelveHour: false) == "07")
    }
}

@MainActor
@Suite("Weather widget") struct WeatherWidgetTests {
    private let model: NotchViewModel
    private let scratch = ScratchDefaults()

    init() {
        model = NotchViewModel(defaults: scratch.defaults, pasteboard: makePrivatePasteboard(), calendarAccess: .denied,
                               weatherFetcher: FakeFetcher(), locationProvider: FakeLocations(.notDetermined))
    }

    private func cell(_ size: WidgetSize) -> CGSize {
        WidgetGrid.frame(for: size, at: .origin, in: model.pageSize, gap: Theme.grid).size
    }

    private func states() throws -> [(String, WeatherService.State)] {
        var long = try sampleReport(place: "Llanfairpwllgwyngyll")
        long.temperature = -12.4
        long.high = -100
        var short = try sampleReport()
        short.tomorrow = nil
        short.hourly = Array(short.hourly.prefix(2))
        return [
            ("idle", .idle), ("loading", .loading), ("needsLocation", .needsLocation),
            ("failed", .failed("Couldn't load the weather.")),
            ("ready", .ready(try sampleReport())), ("long place", .ready(long)),
            ("ready with city", .ready(try sampleReport(place: "Paris"))),
            ("no tomorrow, two hours", .ready(short)),
        ]
    }

    @Test func kindIsDefined() {
        #expect(WeatherKindInfo.title == "Weather")
        #expect(WidgetKind.weather.symbol == "cloud.sun.fill")
        #expect(WidgetKind.weather.blurb == "Temperature and the next few hours")
        #expect(WidgetKind.weather.sizes == [.small, .wide, .tall, .large])
        #expect(WidgetKind(rawValue: "weather") == .weather)
    }

    @Test func everyStateFitsEverySize() throws {
        for (name, state) in try states() {
            for size in WidgetKind.weather.sizes {
                for twelve in [true, false] {
                    let face = WeatherFace(state: state, unit: .fahrenheit, size: size, accent: model.accent, twelveHour: twelve)
                    let taken = NSHostingController(rootView: face.environment(\.colorScheme, .dark)).sizeThatFits(in: cell(size))
                    let c = cell(size)
                    #expect(taken.height <= c.height + 0.5, "\(name) \(size) twelve=\(twelve): \(taken.height) pt tall in \(c.height)")
                    #expect(taken.width <= c.width + 0.5, "\(name) \(size): \(taken.width) pt wide in \(c.width)")
                }
            }
        }
    }

    @Test func liveWidgetFitsInThePage() {
        for size in WidgetKind.weather.sizes {
            let item = WidgetItem(id: UUID(), kind: .weather, size: size, position: .origin)
            let view = WidgetView(model: model, item: item, standIn: true)
            let taken = NSHostingController(rootView: view.environment(\.colorScheme, .dark)).sizeThatFits(in: cell(size))
            #expect(taken.height <= cell(size).height + 0.5)
            #expect(taken.width <= cell(size).width + 0.5)
        }
    }

    @Test func rendersNonEmptyImages() throws {
        for (name, state) in try states() {
            for size in WidgetKind.weather.sizes {
                let face = WeatherFace(state: state, unit: .celsius, size: size, accent: model.accent)
                    .frame(width: cell(size).width, height: cell(size).height)
                    .environment(\.colorScheme, .dark)
                let renderer = ImageRenderer(content: face)
                let image = try #require(renderer.cgImage, "\(name) \(size)")
                #expect(image.width > 0 && image.height > 0)
                let rep = NSBitmapImageRep(cgImage: image)
                var painted = false
                outer: for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
                    for y in stride(from: 0, to: rep.pixelsHigh, by: 3) where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                        painted = true
                        break outer
                    }
                }
                #expect(painted, "\(name) \(size) drew nothing")
            }
        }
    }
}

private enum WeatherKindInfo { static let title = WidgetKind.weather.title }

@MainActor
@Suite("Weather onboarding row") struct WeatherOnboardingTests {
    @Test func permissionListIncludesLocation() {
        #expect(OnboardingPermission.allCases.contains(.location))
        #expect(OnboardingPermission.location.reason == "To show local weather. Approximate only.")
        #expect(OnboardingPermission.location.settingsURL.absoluteString.contains("Privacy_LocationServices"))
    }
}
