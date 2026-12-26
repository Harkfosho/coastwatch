import Foundation

// MARK: - Tides

public struct TidePoint: Codable, Hashable, Sendable {
    public let time: Date
    public let heightMeters: Double

    public init(time: Date, heightMeters: Double) {
        self.time = time
        self.heightMeters = heightMeters
    }
}

public struct TideExtreme: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case high, low }

    public let time: Date
    public let heightMeters: Double
    public let kind: Kind

    public init(time: Date, heightMeters: Double, kind: Kind) {
        self.time = time
        self.heightMeters = heightMeters
        self.kind = kind
    }
}

/// Hourly tide heights plus the day's highs and lows, covering today and the next seven days.
public struct TideForecast: Codable, Hashable, Sendable {
    public let stationID: String
    public let points: [TidePoint]
    public let extremes: [TideExtreme]

    public init(stationID: String, points: [TidePoint], extremes: [TideExtreme]) {
        self.stationID = stationID
        self.points = points.sorted { $0.time < $1.time }
        self.extremes = extremes.sorted { $0.time < $1.time }
    }

    /// Height at any instant, linearly interpolated between hourly predictions.
    public func height(at date: Date) -> Double? {
        guard let first = points.first, let last = points.last,
              date >= first.time, date <= last.time,
              let upperIndex = points.firstIndex(where: { $0.time >= date }) else { return nil }
        let upper = points[upperIndex]
        if upper.time == date { return upper.heightMeters }
        let lower = points[upperIndex - 1]
        let fraction = date.timeIntervalSince(lower.time) / upper.time.timeIntervalSince(lower.time)
        return lower.heightMeters + (upper.heightMeters - lower.heightMeters) * fraction
    }

    public func nextExtreme(after date: Date) -> TideExtreme? {
        extremes.first { $0.time > date }
    }

    public func nextExtreme(_ kind: TideExtreme.Kind, after date: Date) -> TideExtreme? {
        extremes.first { $0.kind == kind && $0.time > date }
    }

    public func points(onDayContaining date: Date) -> [TidePoint] {
        let calendar = PacificTime.calendar
        return points.filter { calendar.isDate($0.time, inSameDayAs: date) }
    }

    public func extremes(onDayContaining date: Date) -> [TideExtreme] {
        let calendar = PacificTime.calendar
        return extremes.filter { calendar.isDate($0.time, inSameDayAs: date) }
    }
}

// MARK: - Marine

public struct MarineHour: Codable, Hashable, Sendable {
    public let time: Date
    public let waveHeightMeters: Double?
    public let wavePeriodSeconds: Double?
    public let waveDirectionDegrees: Double?
    public let waterTemperatureCelsius: Double?
    /// Swell fields were added after the first release. They are optional so cache entries
    /// written without them still decode.
    public let swellHeightMeters: Double?
    public let swellPeriodSeconds: Double?
    /// The direction the swell comes from, in degrees clockwise from north.
    public let swellDirectionDegrees: Double?

    public init(time: Date, waveHeightMeters: Double?, wavePeriodSeconds: Double?,
                waveDirectionDegrees: Double?, waterTemperatureCelsius: Double?,
                swellHeightMeters: Double? = nil, swellPeriodSeconds: Double? = nil,
                swellDirectionDegrees: Double? = nil) {
        self.time = time
        self.waveHeightMeters = waveHeightMeters
        self.wavePeriodSeconds = wavePeriodSeconds
        self.waveDirectionDegrees = waveDirectionDegrees
        self.waterTemperatureCelsius = waterTemperatureCelsius
        self.swellHeightMeters = swellHeightMeters
        self.swellPeriodSeconds = swellPeriodSeconds
        self.swellDirectionDegrees = swellDirectionDegrees
    }
}

public struct MarineForecast: Codable, Hashable, Sendable {
    public let hours: [MarineHour]

    public init(hours: [MarineHour]) {
        self.hours = hours.sorted { $0.time < $1.time }
    }

    /// The forecast hour that contains `date`.
    public func hour(containing date: Date) -> MarineHour? {
        hours.last { $0.time <= date && date.timeIntervalSince($0.time) < 3_600 }
    }
}

// MARK: - Weather

public struct WeatherHour: Codable, Hashable, Sendable {
    public let time: Date
    public let airTemperatureCelsius: Double?
    public let windSpeedKph: Double?
    /// Added in 1.1. Optional so cache entries written without it still decode.
    public let uvIndex: Double?
    /// 0–100. Added in 1.1, like `uvIndex`.
    public let rainChancePercent: Double?

    public init(time: Date, airTemperatureCelsius: Double?, windSpeedKph: Double?, uvIndex: Double? = nil,
                rainChancePercent: Double? = nil) {
        self.uvIndex = uvIndex
        self.rainChancePercent = rainChancePercent
        self.time = time
        self.airTemperatureCelsius = airTemperatureCelsius
        self.windSpeedKph = windSpeedKph
    }
}

public struct SunTimes: Codable, Hashable, Sendable {
    public let sunrise: Date
    public let sunset: Date

    public init(sunrise: Date, sunset: Date) {
        self.sunrise = sunrise
        self.sunset = sunset
    }
}

public struct WeatherForecast: Codable, Hashable, Sendable {
    public let hours: [WeatherHour]
    public let sunTimes: [SunTimes]

    public init(hours: [WeatherHour], sunTimes: [SunTimes]) {
        self.hours = hours.sorted { $0.time < $1.time }
        self.sunTimes = sunTimes.sorted { $0.sunrise < $1.sunrise }
    }

    public func hour(containing date: Date) -> WeatherHour? {
        hours.last { $0.time <= date && date.timeIntervalSince($0.time) < 3_600 }
    }

    public func sunTimes(onDayContaining date: Date) -> SunTimes? {
        let calendar = PacificTime.calendar
        return sunTimes.first { calendar.isDate($0.sunrise, inSameDayAs: date) }
    }
}

// MARK: - Earthquakes

public struct Quake: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let magnitude: Double
    public let place: String
    public let time: Date
    public let coordinate: Coordinate
    public let depthKilometers: Double
    public let detailURL: URL?

    public init(id: String, magnitude: Double, place: String, time: Date,
                coordinate: Coordinate, depthKilometers: Double, detailURL: URL?) {
        self.id = id
        self.magnitude = magnitude
        self.place = place
        self.time = time
        self.coordinate = coordinate
        self.depthKilometers = depthKilometers
        self.detailURL = detailURL
    }
}

/// Which earthquakes to ask USGS for.
public struct QuakeQuery: Hashable, Sendable {
    public let center: Coordinate
    public let radiusKilometers: Double
    public let minimumMagnitude: Double
    public let lookbackDays: Int

    public init(center: Coordinate, radiusKilometers: Double, minimumMagnitude: Double, lookbackDays: Int) {
        self.center = center
        self.radiusKilometers = radiusKilometers
        self.minimumMagnitude = minimumMagnitude
        self.lookbackDays = lookbackDays
    }

    /// Magnitude 2+ within 300 km of San Diego over the past week. Screens filter this locally.
    public static let sanDiegoRegion = QuakeQuery(center: .sanDiego, radiusKilometers: 300, minimumMagnitude: 2, lookbackDays: 7)
}
