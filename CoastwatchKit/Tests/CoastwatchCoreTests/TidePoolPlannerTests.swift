@testable import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@Suite("SolarCalculator")
struct SolarCalculatorTests {
    /// Open-Meteo's times for Ocean Beach, recorded on 26 Dec 2026.
    @Test("Matches published sun times within three minutes", arguments: [
        ("2026-12-26", "06:49", "16:49"),
        ("2027-01-10", "06:51", "17:01"),
    ])
    func matchesPublished(_ day: String, _ sunrise: String, _ sunset: String) throws {
        let beach = try #require(BeachCatalog.beach(id: "ocean-beach"))
        let sun = try #require(SolarCalculator.sunTimes(onDayContaining: pacific("\(day) 12:00"), at: beach.coordinate))
        #expect(abs(sun.sunrise.timeIntervalSince(pacific("\(day) \(sunrise)"))) <= 180)
        #expect(abs(sun.sunset.timeIntervalSince(pacific("\(day) \(sunset)"))) <= 180)
    }

    @Test("Agrees with every day of the recorded weather forecast")
    func matchesForecast() async throws {
        let beach = BeachCatalog.defaultBeach
        let recorded = try await Fixtures.services().weather.weather(at: beach.coordinate, day: Fixtures.referenceDate, policy: .returnCacheElseLoad).value.sunTimes
        #expect(recorded.count == 8)
        for expected in recorded {
            let sun = try #require(SolarCalculator.sunTimes(onDayContaining: expected.sunrise, at: beach.coordinate))
            #expect(abs(sun.sunrise.timeIntervalSince(expected.sunrise)) <= 180)
            #expect(abs(sun.sunset.timeIntervalSince(expected.sunset)) <= 180)
        }
    }

    @Test("Uses the Pacific day at any hour, across daylight saving, and has no answer in polar night")
    func edges() throws {
        let coordinate = Coordinate.sanDiego
        for hour in ["00:00", "23:59"] {
            let sun = try #require(SolarCalculator.sunTimes(onDayContaining: pacific("2027-03-14 \(hour)"), at: coordinate))
            #expect(PacificTime.dayStamp(sun.sunrise) == "20270314")
            #expect(PacificTime.dayStamp(sun.sunset) == "20270314")
        }
        #expect(SolarCalculator.sunTimes(onDayContaining: pacific("2026-12-21 12:00"), at: Coordinate(latitude: 80, longitude: -117)) == nil)
    }
}

@Suite("TidePoolPlanner")
struct TidePoolPlannerTests {
    private let now = Fixtures.referenceDate
    private let beach = BeachCatalog.beach(id: "swamis")!

    private func low(_ time: String, _ height: Double) -> TideExtreme {
        TideExtreme(time: pacific(time), heightMeters: height, kind: .low)
    }

    private func report(marineFails: Bool = false, alerts: [HazardAlert] = []) async -> BeachReport {
        let base = await Fixtures.services().forecast.report(for: beach)
        return BeachReport(beach: beach, day: base.day, tides: base.tides,
                           marine: marineFails ? .failure(LoadFailure(URLError(.timedOut))) : base.marine, weather: base.weather,
                           alerts: .success(Cached(value: alerts, fetchedAt: now, origin: .network)), surfZone: base.surfZone)
    }

    @Test("Only the three beaches with tide pools")
    func beaches() {
        #expect(TidePoolPlanner.beaches.map(\.id) == ["swamis", "tide-beach", "ocean-beach"])
    }

    @Test("Keeps future daylight lows at or below zero, soonest first")
    func filters() async {
        let extremes = [
            low("2026-12-20 12:48", -0.07), low("2026-12-07 14:38", 0), // kept, out of order
            low("2026-12-06 11:59", -0.5), // past
            low("2026-12-08 15:11", 0.01), // too high
            low("2026-12-09 04:00", -0.5), low("2026-12-11 17:30", -0.5), // dark
            TideExtreme(time: pacific("2026-12-10 12:00"), heightMeters: -0.5, kind: .high),
        ]
        let times = await TidePoolPlanner().times(at: beach, extremes: extremes, report: report(), now: now)
        #expect(times.map(\.low.time) == [pacific("2026-12-07 14:38"), pacific("2026-12-20 12:48")])
    }

    @Test("Finds the recorded winter's lows, with conditions only as far as the forecast goes")
    func recorded() async throws {
        let extremes = try await Fixtures.services().tides
            .extremes(for: beach.tideStation, startingOn: now, days: TidePoolPlanner.daysAhead, policy: .returnCacheElseLoad).value
        let times = await TidePoolPlanner().times(at: beach, extremes: extremes, report: report(), now: now)
        #expect(times.first?.low.time == pacific("2026-12-06 14:04"))
        #expect(times.last?.low.time == pacific("2027-03-05 14:02"))
        let lowest = try #require(times.min { $0.low.heightMeters < $1.low.heightMeters })
        #expect(lowest.low == low("2027-01-21 14:48", -0.577))
        #expect(lowest.isVeryLow)
        for time in times {
            #expect((time.conditions != nil) == (time.low.time < pacific("2026-12-14 00:00")))
        }
        let first = try #require(times.first?.conditions)
        #expect(first.score != nil)
        #expect(first.waveHeightMeters != nil)
    }

    @Test("Without wave data there is no score, so low water alone never looks safe")
    func missingWaves() async throws {
        let times = await TidePoolPlanner().times(at: beach, extremes: [low("2026-12-07 14:38", -0.2)], report: report(marineFails: true), now: now)
        let conditions = try #require(times.first?.conditions)
        #expect(conditions.score == nil)
        #expect(conditions.waveHeightMeters == nil)
    }

    @Test("A High Surf Advisory is listed and holds the score below good")
    func safetyLimit() async throws {
        let advisory = HazardAlert(id: "a", event: "High Surf Advisory", severity: "Minor", start: pacific("2026-12-07 04:00"),
                                   end: pacific("2026-12-07 20:00"), details: "", instruction: nil)
        let lows = [low("2026-12-07 14:38", -0.2), low("2026-12-08 15:11", -0.22)]
        let times = await TidePoolPlanner().times(at: beach, extremes: lows, report: report(alerts: [advisory]), now: now)
        let limited = try #require(times.first?.conditions)
        #expect(limited.alerts.map(\.event) == ["High Surf Advisory"])
        #expect(limited.isLimitedBySafety)
        #expect(try #require(limited.score) <= 30)
        #expect(times.last?.conditions?.alerts.isEmpty == true)
        // The surf zone forecast doesn't reach the 8th: unknown, not low.
        #expect(times.last?.conditions?.ripCurrentRisk == nil)
    }

    @Test("Warns when less than an hour of light is left")
    func nearSunset() async {
        let times = await TidePoolPlanner().times(at: beach, extremes: [low("2026-12-10 16:19", -0.17), low("2026-12-07 14:38", -0.2)],
                                                  report: report(), now: now)
        #expect(times.map(\.isNearSunset) == [false, true])
    }

    @Test("A planner time, its reminder and a low-tide alert share one ID")
    func sharedID() async throws {
        let time = try #require(await TidePoolPlanner().times(at: beach, extremes: [low("2026-12-20 12:48", -0.07)], report: report(), now: now).first)
        let reminder = TidePoolReminder(time)
        #expect(reminder.id == time.id)
        #expect(reminder.id == LowTideAlert(beach: beach, low: time.low).id)
        #expect(reminder.fireDate == pacific("2026-12-19 12:48"))
    }

    @Test("Saved reminders come back soonest first")
    func store() throws {
        let store = TidePoolReminderStore(defaults: try #require(UserDefaults(suiteName: "planner.\(UUID().uuidString)")))
        #expect(store.reminders.isEmpty)
        let late = TidePoolReminder(beachID: "swamis", low: low("2027-01-21 14:48", -0.577))
        let soon = TidePoolReminder(beachID: "ocean-beach", low: low("2026-12-20 12:48", -0.07))
        store.reminders = [late, soon]
        #expect(store.reminders == [soon, late])
    }

    @Test("NOAA: 90 days of highs and lows take one request, and yesterday's copy still works offline")
    func extremesRequest() async throws {
        let isOffline = MutableFlag(false)
        let http = StubHTTPClient { request in
            if isOffline.value { throw URLError(.notConnectedToInternet) }
            return try Fixtures.data(named: FixtureHTTPClient.fixtureName(for: request.url!))
        }
        let clock = MutableClock(now)
        let repository = NOAATideRepository(http: http, loader: CachedLoader(store: InMemoryCacheStore(), clock: clock))
        let first = try await repository.extremes(for: .laJolla, startingOn: clock.now(), days: 90, policy: .returnCacheElseLoad)
        #expect(first.value.count == 342)
        #expect(http.requestCount == 1)
        let url = try #require(http.requestedURLs.first?.absoluteString)
        #expect(url.contains("interval=hilo"))
        #expect(url.contains("begin_date=20261206"))
        #expect(url.contains("end_date=20270305"))

        isOffline.value = true
        clock.advance(by: 25 * 3_600)
        let stale = try await repository.extremes(for: .laJolla, startingOn: clock.now(), days: 90, policy: .returnCacheElseLoad)
        #expect(stale.origin == .staleCache)
        #expect(stale.value == first.value)
    }
}
