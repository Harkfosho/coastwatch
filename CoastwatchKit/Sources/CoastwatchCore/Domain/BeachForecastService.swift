import Foundation

/// Today at one beach: each source loads independently, so a marine outage still shows tides.
public struct BeachReport: Sendable {
    public let beach: Beach
    public let day: Date
    public let tides: Result<Cached<TideForecast>, LoadFailure>
    public let marine: Result<Cached<MarineForecast>, LoadFailure>
    public let weather: Result<Cached<WeatherForecast>, LoadFailure>
    public let conditions: [HourlyConditions]
    public let scores: [HourScore]
    public let bestWindow: BeachWindow?

    public init(
        beach: Beach, day: Date,
        tides: Result<Cached<TideForecast>, LoadFailure>,
        marine: Result<Cached<MarineForecast>, LoadFailure>,
        weather: Result<Cached<WeatherForecast>, LoadFailure>,
        scorer: BeachWindowScorer = BeachWindowScorer()
    ) {
        self.beach = beach
        self.day = day
        self.tides = tides
        self.marine = marine
        self.weather = weather

        let tideForecast = try? tides.get().value
        let marineForecast = try? marine.get().value
        let weatherForecast = try? weather.get().value
        let sun = weatherForecast?.sunTimes(onDayContaining: day)

        let conditions = PacificTime.hours(ofDayContaining: day).map { hour in
            let sea = marineForecast?.hour(containing: hour)
            let air = weatherForecast?.hour(containing: hour)
            return HourlyConditions(
                time: hour,
                tideHeightMeters: tideForecast?.height(at: hour),
                waveHeightMeters: sea?.waveHeightMeters,
                wavePeriodSeconds: sea?.wavePeriodSeconds,
                windSpeedKph: air?.windSpeedKph,
                airTemperatureCelsius: air?.airTemperatureCelsius,
                waterTemperatureCelsius: sea?.waterTemperatureCelsius,
                isDaylight: Self.isDaylight(hour, sun: sun),
                waveDirectionDegrees: sea?.waveDirectionDegrees,
                swellHeightMeters: sea?.swellHeightMeters,
                swellPeriodSeconds: sea?.swellPeriodSeconds,
                swellDirectionDegrees: sea?.swellDirectionDegrees
            )
        }
        self.conditions = conditions
        let scores = scorer.score(conditions)
        self.scores = scores
        self.bestWindow = scorer.bestWindow(in: scores)
    }

    public var sunTimes: SunTimes? {
        (try? weather.get().value)?.sunTimes(onDayContaining: day)
    }

    /// The oldest fetch time across sources that loaded, for "Updated 20 min ago".
    public var oldestFetch: Date? {
        [Self.metadata(tides), Self.metadata(marine), Self.metadata(weather)].compactMap { $0?.fetchedAt }.min()
    }

    /// True if any section is showing expired cache because the network failed.
    public var isShowingStaleData: Bool {
        [Self.metadata(tides), Self.metadata(marine), Self.metadata(weather)].contains { $0?.origin == .staleCache }
    }

    public func conditions(at date: Date) -> HourlyConditions? {
        conditions.last { $0.time <= date }
    }

    public func score(at date: Date) -> HourScore? {
        scores.last { $0.time <= date }
    }

    /// An hour counts as daylight if most of it is between sunrise and sunset.
    /// Without sun data (weather failed), 7 AM–5 PM is used as a conservative fallback.
    static func isDaylight(_ hourStart: Date, sun: SunTimes?) -> Bool {
        if let sun {
            return hourStart.addingTimeInterval(3_600) > sun.sunrise.addingTimeInterval(30 * 60)
                && hourStart < sun.sunset.addingTimeInterval(-30 * 60)
        }
        let hour = PacificTime.calendar.component(.hour, from: hourStart)
        return (7..<17).contains(hour)
    }

    private static func metadata<V>(_ result: Result<Cached<V>, LoadFailure>) -> (fetchedAt: Date, origin: DataOrigin)? {
        guard case .success(let cached) = result else { return nil }
        return (cached.fetchedAt, cached.origin)
    }
}

/// Combines the tide, marine and weather repositories into a scored `BeachReport`.
public struct BeachForecastService: Sendable {
    private let tides: any TideRepository
    private let marine: any MarineRepository
    private let weather: any WeatherRepository
    private let clock: any DateProviding
    private let scorer: BeachWindowScorer

    public init(tides: any TideRepository, marine: any MarineRepository, weather: any WeatherRepository,
                clock: any DateProviding, scorer: BeachWindowScorer = BeachWindowScorer()) {
        self.tides = tides
        self.marine = marine
        self.weather = weather
        self.clock = clock
        self.scorer = scorer
    }

    public func report(for beach: Beach, policy: RefreshPolicy = .returnCacheElseLoad) async -> BeachReport {
        let day = clock.now()
        async let tideResult = Self.capture { try await tides.tides(for: beach.tideStation, startingOn: day, policy: policy) }
        async let marineResult = Self.capture { try await marine.marine(at: beach.coordinate, day: day, policy: policy) }
        async let weatherResult = Self.capture { try await weather.weather(at: beach.coordinate, day: day, policy: policy) }
        return await BeachReport(
            beach: beach, day: day,
            tides: tideResult, marine: marineResult, weather: weatherResult,
            scorer: scorer
        )
    }

    private static func capture<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Result<T, LoadFailure> {
        do {
            return .success(try await work())
        } catch {
            return .failure(LoadFailure(error))
        }
    }
}
