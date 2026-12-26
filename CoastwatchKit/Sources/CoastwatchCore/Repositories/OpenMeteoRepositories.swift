import Foundation

public protocol MarineRepository: Sendable {
    func marine(at coordinate: Coordinate, day: Date, policy: RefreshPolicy) async throws -> Cached<MarineForecast>
}

public protocol WeatherRepository: Sendable {
    func weather(at coordinate: Coordinate, day: Date, policy: RefreshPolicy) async throws -> Cached<WeatherForecast>
}

/// Open-Meteo marine forecast (waves, water temperature). Forecasts update often: 1 hour cache.
public struct OpenMeteoMarineRepository: MarineRepository {
    public static let maxAge: TimeInterval = 60 * 60
    static let baseURL = "https://marine-api.open-meteo.com/v1/marine"

    private let http: any HTTPClient
    private let loader: CachedLoader

    public init(http: any HTTPClient, loader: CachedLoader) {
        self.http = http
        self.loader = loader
    }

    public func marine(at coordinate: Coordinate, day: Date, policy: RefreshPolicy) async throws -> Cached<MarineForecast> {
        let http = self.http
        let key = "marine.week.\(OpenMeteo.coordinateKey(coordinate)).\(PacificTime.dayStamp(day))"
        return try await loader.load(key: key, maxAge: Self.maxAge, policy: policy) {
            let url = try Self.url(for: coordinate)
            let data = try await http.data(for: .get(url))
            return try Self.decode(data)
        }
    }

    static func url(for coordinate: Coordinate) throws -> URL {
        try URLComponents.url(baseURL, OpenMeteo.commonItems(coordinate).merging([
            "hourly": "wave_height,wave_period,wave_direction,sea_surface_temperature,swell_wave_height,swell_wave_period,swell_wave_direction",
        ]) { $1 })
    }

    static func decode(_ data: Data) throws -> MarineForecast {
        struct Response: Decodable {
            struct Hourly: Decodable {
                let time: [String]
                let wave_height: [Double?]
                let wave_period: [Double?]
                let wave_direction: [Double?]
                let sea_surface_temperature: [Double?]
                // Optional: a response without swell still decodes.
                let swell_wave_height: [Double?]?
                let swell_wave_period: [Double?]?
                let swell_wave_direction: [Double?]?
            }
            let hourly: Hourly
        }
        let hourly = try JSONDecoder().decode(Response.self, from: data).hourly
        let hours = try hourly.time.enumerated().map { index, time in
            MarineHour(
                time: try OpenMeteo.date(time),
                waveHeightMeters: hourly.wave_height[safe: index] ?? nil,
                wavePeriodSeconds: hourly.wave_period[safe: index] ?? nil,
                waveDirectionDegrees: hourly.wave_direction[safe: index] ?? nil,
                waterTemperatureCelsius: hourly.sea_surface_temperature[safe: index] ?? nil,
                swellHeightMeters: hourly.swell_wave_height?[safe: index] ?? nil,
                swellPeriodSeconds: hourly.swell_wave_period?[safe: index] ?? nil,
                swellDirectionDegrees: hourly.swell_wave_direction?[safe: index] ?? nil
            )
        }
        return MarineForecast(hours: hours)
    }
}

/// Open-Meteo weather forecast (wind, air temperature, UV, chance of rain, sunrise and sunset). 1 hour cache.
public struct OpenMeteoWeatherRepository: WeatherRepository {
    public static let maxAge: TimeInterval = 60 * 60
    static let baseURL = "https://api.open-meteo.com/v1/forecast"

    private let http: any HTTPClient
    private let loader: CachedLoader

    public init(http: any HTTPClient, loader: CachedLoader) {
        self.http = http
        self.loader = loader
    }

    public func weather(at coordinate: Coordinate, day: Date, policy: RefreshPolicy) async throws -> Cached<WeatherForecast> {
        let http = self.http
        let key = "weather.week.\(OpenMeteo.coordinateKey(coordinate)).\(PacificTime.dayStamp(day))"
        return try await loader.load(key: key, maxAge: Self.maxAge, policy: policy) {
            let url = try Self.url(for: coordinate)
            let data = try await http.data(for: .get(url))
            return try Self.decode(data)
        }
    }

    static func url(for coordinate: Coordinate) throws -> URL {
        try URLComponents.url(baseURL, OpenMeteo.commonItems(coordinate).merging([
            "hourly": "temperature_2m,wind_speed_10m,uv_index,precipitation_probability",
            "daily": "sunrise,sunset",
        ]) { $1 })
    }

    static func decode(_ data: Data) throws -> WeatherForecast {
        struct Response: Decodable {
            struct Hourly: Decodable {
                let time: [String]
                let temperature_2m: [Double?]
                let wind_speed_10m: [Double?]
                // Optional: a response without UV still decodes.
                let uv_index: [Double?]?
                // Optional: a response without rain still decodes.
                let precipitation_probability: [Double?]?
            }
            struct Daily: Decodable {
                let sunrise: [String]
                let sunset: [String]
            }
            let hourly: Hourly
            let daily: Daily
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let hours = try response.hourly.time.enumerated().map { index, time in
            WeatherHour(
                time: try OpenMeteo.date(time),
                airTemperatureCelsius: response.hourly.temperature_2m[safe: index] ?? nil,
                windSpeedKph: response.hourly.wind_speed_10m[safe: index] ?? nil,
                uvIndex: response.hourly.uv_index?[safe: index] ?? nil,
                rainChancePercent: response.hourly.precipitation_probability?[safe: index] ?? nil
            )
        }
        let sun = try zip(response.daily.sunrise, response.daily.sunset).map { rise, set in
            SunTimes(sunrise: try OpenMeteo.date(rise), sunset: try OpenMeteo.date(set))
        }
        return WeatherForecast(hours: hours, sunTimes: sun)
    }
}

enum OpenMeteo {
    static func commonItems(_ coordinate: Coordinate) -> [String: String] {
        [
            "latitude": String(format: "%.4f", coordinate.latitude),
            "longitude": String(format: "%.4f", coordinate.longitude),
            "forecast_days": String(PacificTime.forecastDays),
            "timezone": PacificTime.timeZone.identifier,
        ]
    }

    static func coordinateKey(_ coordinate: Coordinate) -> String {
        String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
    }

    static func date(_ text: String) throws -> Date {
        guard let date = PacificTime.parseLocalTimestamp(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Bad Open-Meteo time \(text)"))
        }
        return date
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
