import Foundation

/// Today at one beach: each source loads independently, so a marine outage still shows tides.
public struct BeachReport: Sendable {
    public let beach: Beach
    public let day: Date
    public let tides: Result<Cached<TideForecast>, LoadFailure>
    public let marine: Result<Cached<MarineForecast>, LoadFailure>
    public let weather: Result<Cached<WeatherForecast>, LoadFailure>
    /// Nil when safety information is turned off.
    public let alerts: Result<Cached<[HazardAlert]>, LoadFailure>?
    public let surfZone: Result<Cached<SurfZoneForecast>, LoadFailure>?
    public let activity: BeachActivity
    public let conditions: [HourlyConditions]
    public let scores: [HourScore]
    public let bestWindow: BeachWindow?

    public init(
        beach: Beach, day: Date,
        tides: Result<Cached<TideForecast>, LoadFailure>,
        marine: Result<Cached<MarineForecast>, LoadFailure>,
        weather: Result<Cached<WeatherForecast>, LoadFailure>,
        alerts: Result<Cached<[HazardAlert]>, LoadFailure>? = nil,
        surfZone: Result<Cached<SurfZoneForecast>, LoadFailure>? = nil,
        activity: BeachActivity = .walk
    ) {
        self.beach = beach
        self.day = day
        self.tides = tides
        self.marine = marine
        self.weather = weather
        self.alerts = alerts
        self.surfZone = surfZone
        self.activity = activity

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
                swellDirectionDegrees: sea?.swellDirectionDegrees,
                uvIndex: air?.uvIndex,
                rainChancePercent: air?.rainChancePercent
            )
        }
        self.conditions = conditions
        let scorer = BeachWindowScorer(activity: activity)
        let scores = scorer.score(conditions, safety: SafetyOutlook(
            alerts: (try? alerts?.get().value) ?? [],
            surfZone: try? surfZone?.get().value,
            hasPoorWaterHistory: alerts != nil && beach.hasPoorWaterHistory
        ))
        self.scores = scores
        self.bestWindow = scorer.bestWindow(in: scores)
    }

    /// The same data scored for another activity, without loading anything.
    public func rescored(for activity: BeachActivity) -> BeachReport {
        BeachReport(beach: beach, day: day, tides: tides, marine: marine, weather: weather,
                    alerts: alerts, surfZone: surfZone, activity: activity)
    }

    /// Alerts in effect or still to come, soonest first.
    public func alerts(notEndedBy date: Date) -> [HazardAlert] {
        ((try? alerts?.get().value) ?? []).filter { !$0.hasEnded(by: date) }
    }

    public func ripCurrentRisk(at date: Date) -> RipCurrentRisk? {
        (try? surfZone?.get().value)?.ripCurrentRisk(onDayContaining: date)
    }

    /// True when alerts couldn't be loaded, or only an old copy could: having none to show
    /// then doesn't mean there are none.
    public var alertsAreUnverified: Bool {
        switch alerts {
        case .failure: true
        case .success(let cached): cached.origin == .staleCache
        case nil: false
        }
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
    private let safety: any SafetyRepository
    private let clock: any DateProviding

    public init(tides: any TideRepository, marine: any MarineRepository, weather: any WeatherRepository,
                safety: any SafetyRepository, clock: any DateProviding) {
        self.tides = tides
        self.marine = marine
        self.weather = weather
        self.safety = safety
        self.clock = clock
    }

    /// `includesSafety` is false when the `safetyAlerts` flag is off: nothing is fetched or limited.
    public func report(for beach: Beach, activity: BeachActivity = .walk, includesSafety: Bool = true,
                       policy: RefreshPolicy = .returnCacheElseLoad) async -> BeachReport {
        let day = clock.now()
        async let tideResult = Self.capture { try await tides.tides(for: beach.tideStation, startingOn: day, policy: policy) }
        async let marineResult = Self.capture { try await marine.marine(at: beach.coordinate, day: day, policy: policy) }
        async let weatherResult = Self.capture { try await weather.weather(at: beach.coordinate, day: day, policy: policy) }
        async let alertResult = includesSafety
            ? Self.capture { try await safety.alerts(at: beach.coordinate, policy: policy) } : nil
        async let surfZoneResult = includesSafety
            ? Self.capture { try await safety.surfZone(policy: policy) } : nil
        return await BeachReport(
            beach: beach, day: day,
            tides: tideResult, marine: marineResult, weather: weatherResult,
            alerts: alertResult, surfZone: surfZoneResult, activity: activity
        )
    }

    /// Reports for several beaches, loaded at the same time and returned in the same order.
    public func reports(for beaches: [Beach], activity: BeachActivity = .walk, includesSafety: Bool = true,
                        policy: RefreshPolicy = .returnCacheElseLoad) async -> [BeachReport] {
        await withTaskGroup(of: (Int, BeachReport).self) { group in
            for (index, beach) in beaches.enumerated() {
                group.addTask {
                    (index, await report(for: beach, activity: activity, includesSafety: includesSafety, policy: policy))
                }
            }
            var reports: [(Int, BeachReport)] = []
            for await result in group { reports.append(result) }
            return reports.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func capture<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Result<T, LoadFailure> {
        do {
            return .success(try await work())
        } catch {
            return .failure(LoadFailure(error))
        }
    }
}
