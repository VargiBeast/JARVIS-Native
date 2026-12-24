import Foundation
import JARVISCore

/// Weather and place names from Open-Meteo. Only the place asked about is sent.
public enum WeatherService {
    public struct Place: Equatable, Sendable {
        public var name: String, latitude: Double, longitude: Double
        public init(name: String, latitude: Double, longitude: Double) { self.name = name; self.latitude = latitude; self.longitude = longitude }
    }
    public struct Problem: LocalizedError {
        let text: String
        public var errorDescription: String? { text }
    }

    static func placeURL(_ name: String) -> URL? {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [.init(name: "name", value: String(name.prefix(80))), .init(name: "count", value: "1"), .init(name: "language", value: "en"), .init(name: "format", value: "json")]
        return parts?.url
    }
    static func forecastURL(_ place: Place) -> URL? {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [.init(name: "latitude", value: String(place.latitude)), .init(name: "longitude", value: String(place.longitude)),
            .init(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,wind_speed_10m,weather_code"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "forecast_days", value: "7"), .init(name: "wind_speed_unit", value: "ms"), .init(name: "timezone", value: "auto")]
        return parts?.url
    }

    private static func load(_ url: URL?) async throws -> Data {
        guard let url else { throw Problem(text: "I could not build the weather request.") }
        var request = URLRequest(url: url); request.timeoutInterval = 12
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 200_000 else { throw Problem(text: "The weather service did not answer. Try again in a moment.") }
        return data
    }

    public static func find(_ name: String) async throws -> Place {
        guard let place = try decodePlace(await load(placeURL(name))) else { throw Problem(text: "I could not find a place called \(name).") }
        return place
    }
    static func decodePlace(_ data: Data) throws -> Place? {
        struct Answer: Decodable {
            struct Hit: Decodable { let name: String; let country: String?; let latitude: Double; let longitude: Double }
            let results: [Hit]?
        }
        return try JSONDecoder().decode(Answer.self, from: data).results?.first.map { .init(name: $0.name + ($0.country.map { ", " + $0 } ?? ""), latitude: $0.latitude, longitude: $0.longitude) }
    }

    public static func report(_ place: Place, span: WeatherQuery.Span) async throws -> HUDPresentation {
        guard place.latitude.isFinite, place.longitude.isFinite, (-90...90).contains(place.latitude), (-180...180).contains(place.longitude) else { throw Problem(text: "The saved weather place is not valid. Choose your city again in Settings.") }
        return try card(await load(forecastURL(place)), place: place, span: span)
    }

    static func card(_ data: Data, place: Place, span: WeatherQuery.Span) throws -> HUDPresentation {
        struct Answer: Decodable {
            struct Current: Decodable { let temperature_2m: Double; let relative_humidity_2m: Double?; let apparent_temperature: Double?; let wind_speed_10m: Double?; let weather_code: Int }
            struct Daily: Decodable { let time: [String]; let weather_code: [Int?]; let temperature_2m_max: [Double?]; let temperature_2m_min: [Double?]; let precipitation_probability_max: [Double?]? }
            let current: Current; let daily: Daily
        }
        let answer = try JSONDecoder().decode(Answer.self, from: data), now = answer.current, daily = answer.daily
        func degrees(_ value: Double) -> String { "\(Int(value.rounded())) °C" }
        func name(_ index: Int) -> String {
            if index == 0 { return "Today" }
            if index == 1 { return "Tomorrow" }
            let parts = daily.time[index].split(separator: "-").compactMap { Int($0) }
            var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
            guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return daily.time[index] }
            return ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][calendar.component(.weekday, from: date) - 1]
        }
        func day(_ index: Int) -> (low: Double, high: Double, sky: String, rain: Int?)? {
            guard daily.time.indices.contains(index), daily.weather_code.indices.contains(index), daily.temperature_2m_max.indices.contains(index), daily.temperature_2m_min.indices.contains(index),
                  let high = daily.temperature_2m_max[index], let low = daily.temperature_2m_min[index], let code = daily.weather_code[index] else { return nil }
            let chance = daily.precipitation_probability_max.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return (low, high, sky(code), chance.map { Int($0.rounded()) })
        }
        func line(_ index: Int) -> String? {
            day(index).map { "\($0.sky), \(Int($0.low.rounded())) to \(degrees($0.high))" + ($0.rain.map { ", \($0)% chance of rain or snow" } ?? "") }
        }
        let days: [HUDEntry] = daily.time.indices.prefix(7).compactMap { index in line(index).map { .init(id: "day\(index)", title: name(index), subtitle: $0) } }
        let subtitle = place.name + " · Open-Meteo"
        switch span {
        case .now:
            var speech = "In \(place.name) it's \(degrees(now.temperature_2m)) and \(sky(now.weather_code).lowercased())."
            if let feels = now.apparent_temperature, abs(feels - now.temperature_2m) >= 2 { speech += " It feels like \(degrees(feels))." }
            if let today = day(0) { speech += " Today: \(Int(today.low.rounded())) to \(degrees(today.high))" + (today.rain.map { ", \($0)% chance of rain or snow." } ?? ".") }
            var metrics = [HUDMetric("Now", degrees(now.temperature_2m)), HUDMetric("Sky", sky(now.weather_code))]
            if let feels = now.apparent_temperature { metrics.append(.init("Feels like", degrees(feels))) }
            if let wind = now.wind_speed_10m { metrics.append(.init("Wind", "\(Int(wind.rounded())) m/s")) }
            if let damp = now.relative_humidity_2m { metrics.append(.init("Humidity", "\(Int(damp.rounded()))%")) }
            return .init(topic: .weather, subtitle: subtitle, speech: speech, metrics: metrics, entries: days)
        case .day(let index):
            guard let wanted = day(index), let text = line(index) else { throw Problem(text: "There is no forecast for that day yet.") }
            var metrics = [HUDMetric("High", degrees(wanted.high)), HUDMetric("Low", degrees(wanted.low)), HUDMetric("Sky", wanted.sky)]
            if let rain = wanted.rain { metrics.append(.init("Rain or snow", "\(rain)%", fraction: min(1, max(0, Double(rain) / 100)))) }
            return .init(topic: .weather, subtitle: subtitle, speech: "\(name(index)) in \(place.name): \(text.prefix(1).lowercased() + text.dropFirst()).", metrics: metrics, entries: days)
        case .week:
            return .init(topic: .weather, subtitle: subtitle, speech: "The next days in \(place.name). " + days.map { "\($0.title): \($0.subtitle)." }.joined(separator: " "), metrics: [.init("Now", degrees(now.temperature_2m))], entries: days)
        }
    }

    static func sky(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1, 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Fog"
        case 51...57: return "Drizzle"
        case 61...67, 80...82: return "Rain"
        case 71...77, 85, 86: return "Snow"
        case 95...99: return "Thunderstorms"
        default: return "Mixed weather"
        }
    }
}
