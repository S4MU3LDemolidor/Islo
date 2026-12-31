import Foundation
import Observation

nonisolated struct Place: Codable, Hashable, Identifiable, Sendable {
    var id: Int
    var name: String
    var region: String?
    var country: String?
    var latitude: Double
    var longitude: Double

    var detail: String { [region, country].compactMap { $0 }.joined(separator: ", ") }
}

/// The sky, simple enough for one icon and a couple of words.
nonisolated enum Sky: Equatable, Sendable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, storm

    /// Weather services share these numbers, set by the World Meteorological Organization.
    init(code: Int) {
        self = switch code {
        case 0, 1: .clear
        case 2: .partlyCloudy
        case 45, 48: .fog
        case 51...57: .drizzle
        case 61...67, 80...82: .rain
        case 71...77, 85, 86: .snow
        case 95...99: .storm
        default: .cloudy
        }
    }

    func symbol(isDay: Bool) -> String {
        switch self {
        case .clear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }

    var isWet: Bool { [.drizzle, .rain, .snow, .storm].contains(self) }

    var title: String {
        switch self {
        case .clear: L("Clear sky")
        case .partlyCloudy: L("Partly cloudy")
        case .cloudy: L("Cloudy")
        case .fog: L("Fog")
        case .drizzle: L("Drizzle")
        case .rain: L("Rain")
        case .snow: L("Snow")
        case .storm: L("Thunderstorm")
        }
    }
}

nonisolated struct Forecast: Equatable, Sendable {
    struct Hour: Equatable, Sendable {
        var time: Date
        var celsius: Double
        var sky: Sky
        var isDay: Bool
        var rainChance: Int
    }

    struct Quarter: Equatable, Sendable {
        var time: Date
        var millimeters: Double
        var chance: Int
        var isWet: Bool { millimeters >= 0.1 && chance >= 40 }
    }

    var celsius: Double
    var feelsLike: Double
    var sky: Sky
    var isDay: Bool
    var high: Double
    var low: Double
    var hours: [Hour]
    var quarters: [Quarter]
    var timeZone: TimeZone
    var fetchedAt: Date

    /// Minutes until rain starts, looking about an hour and a half ahead. Nil when it's raining already or stays dry.
    func minutesUntilRain(now: Date = .now) -> Int? {
        let coming = quarters.filter { $0.time > now.addingTimeInterval(-900) }
        guard let first = coming.first, !first.isWet, !sky.isWet, let wet = coming.first(where: \.isWet) else { return nil }
        let minutes = Int((wet.time.timeIntervalSince(now) / 60).rounded())
        return minutes <= 90 ? max(5, (minutes + 2) / 5 * 5) : nil
    }

    var topRainChance: Int { hours.map(\.rainChance).max() ?? 0 }
}

/// Open-Meteo: free, no key, no account. It gets the coordinates of the chosen city and nothing else.
nonisolated enum WeatherAPI {
    private struct Search: Decodable {
        struct Result: Decodable {
            var id: Int, name: String, admin1: String?, country: String?, latitude: Double, longitude: Double
        }
        var results: [Result]?
    }

    @concurrent
    static func places(named name: String, language: String) async throws -> [Place] {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        parts.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "count", value: "6"), URLQueryItem(name: "language", value: language)]
        return try parsePlaces(await fetch(parts.url!))
    }

    static func parsePlaces(_ data: Data) throws -> [Place] {
        try JSONDecoder().decode(Search.self, from: data).results?.map {
            Place(id: $0.id, name: $0.name, region: $0.admin1, country: $0.country, latitude: $0.latitude, longitude: $0.longitude)
        } ?? []
    }

    private struct Answer: Decodable {
        struct Now: Decodable { var temperature_2m: Double, apparent_temperature: Double, is_day: Int, weather_code: Int }
        struct Quarters: Decodable { var time: [Double], precipitation: [Double?], precipitation_probability: [Int?] }
        struct Hours: Decodable { var time: [Double], temperature_2m: [Double?], weather_code: [Int?], precipitation_probability: [Int?], is_day: [Int?] }
        struct Days: Decodable { var temperature_2m_max: [Double?], temperature_2m_min: [Double?] }
        var timezone: String
        var current: Now
        var minutely_15: Quarters
        var hourly: Hours
        var daily: Days
    }

    @concurrent
    static func forecast(for place: Place) async throws -> Forecast {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        // Two decimals are about a kilometre: right for the weather, and no more exact than it has to be.
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", place.latitude)), URLQueryItem(name: "longitude", value: String(format: "%.2f", place.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,is_day,weather_code"),
            URLQueryItem(name: "minutely_15", value: "precipitation,precipitation_probability"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "forecast_days", value: "1"), URLQueryItem(name: "forecast_hours", value: "12"), URLQueryItem(name: "forecast_minutely_15", value: "8"),
            URLQueryItem(name: "timezone", value: "auto"), URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return try parse(await fetch(parts.url!))
    }

    static func parse(_ data: Data, now: Date = .now) throws -> Forecast {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let hourly = answer.hourly, quarterly = answer.minutely_15
        let hours = hourly.time.indices.compactMap { i -> Forecast.Hour? in
            guard let degrees = hourly.temperature_2m[i], let code = hourly.weather_code[i] else { return nil }
            return Forecast.Hour(time: Date(timeIntervalSince1970: hourly.time[i]), celsius: degrees, sky: Sky(code: code),
                                 isDay: hourly.is_day[i] != 0, rainChance: hourly.precipitation_probability[i] ?? 0)
        }
        let quarters = quarterly.time.indices.map { i in
            Forecast.Quarter(time: Date(timeIntervalSince1970: quarterly.time[i]), millimeters: quarterly.precipitation[i] ?? 0,
                             chance: quarterly.precipitation_probability[i] ?? 0)
        }
        let current = answer.current
        return Forecast(celsius: current.temperature_2m, feelsLike: current.apparent_temperature, sky: Sky(code: current.weather_code), isDay: current.is_day != 0,
                        high: answer.daily.temperature_2m_max.first.flatMap { $0 } ?? current.temperature_2m,
                        low: answer.daily.temperature_2m_min.first.flatMap { $0 } ?? current.temperature_2m,
                        hours: hours, quarters: quarters, timeZone: TimeZone(identifier: answer.timezone) ?? .current, fetchedAt: now)
    }

    private static func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}

@Observable
final class WeatherStore {
    private(set) var place: Place? { didSet { defaults.set(try? JSONEncoder().encode(place), forKey: "weather.place") } }
    private(set) var forecast: Forecast?
    private(set) var hasFailed = false

    /// Minutes until it starts.
    @ObservationIgnored var onRain: ((Int) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var warnedAt: Date?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        place = defaults.data(forKey: "weather.place").flatMap { try? JSONDecoder().decode(Place?.self, from: $0) }
    }

    func start() {
        updates?.cancel()
        guard place != nil else { return }
        updates = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(self?.hasFailed == true ? 120 : 900), tolerance: .seconds(60))
            }
        }
    }

    func choose(_ new: Place?) {
        place = new
        (forecast, hasFailed, warnedAt) = (nil, false, nil)
        start()
    }

    /// The Mac may have been asleep since the last update.
    func cardAppeared() {
        if place != nil, forecast.map({ $0.fetchedAt.timeIntervalSinceNow < -900 }) ?? true { start() }
    }

    private func refresh() async {
        guard let place else { return }
        #if DEBUG
        if isSimulated { return }
        #endif
        let new = try? await WeatherAPI.forecast(for: place)
        guard !Task.isCancelled, place == self.place else { return }
        hasFailed = new == nil
        if let new { apply(new) }
    }

    func apply(_ new: Forecast, now: Date = .now) {
        forecast = new
        guard let minutes = new.minutesUntilRain(now: now), warnedAt.map({ now.timeIntervalSince($0) > 3 * 3600 }) ?? true else { return }
        warnedAt = now
        onRain?(minutes)
    }

    #if DEBUG
    @ObservationIgnored private var isSimulated = false

    func simulate(_ place: Place, _ forecast: Forecast) {
        isSimulated = true
        self.place = place
        warnedAt = nil
        apply(forecast)
    }
    #endif
}

/// Celsius or Fahrenheit.
nonisolated enum Degrees: String, CaseIterable, Sendable {
    case celsius, fahrenheit

    /// What people around here use.
    static var local: Degrees { Locale.current.measurementSystem == .us ? .fahrenheit : .celsius }

    func text(_ celsius: Double) -> String {
        let value = self == .celsius ? celsius : celsius * 9 / 5 + 32
        // Without this, -0.4 would read "-0°".
        return "\(Int(value.rounded()))°"
    }
}
