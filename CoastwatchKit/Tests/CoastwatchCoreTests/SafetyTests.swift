@testable import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@Suite("Weather Service safety data")
struct SafetyRepositoryTests {
    let clock = MutableClock(pacific("2026-12-25 15:00"))

    private func repository(_ http: any HTTPClient) -> NWSSafetyRepository {
        NWSSafetyRepository(http: http, loader: CachedLoader(store: InMemoryCacheStore(), clock: clock))
    }

    @Test("Alerts: asks for the coast and the beach's point, and decodes a recorded High Surf Advisory")
    func alerts() async throws {
        let http = StubHTTPClient { _ in try Fixtures.data(named: "nws-alerts-high-surf") }
        let alerts = try await repository(http).alerts(at: BeachCatalog.defaultBeach.coordinate, policy: .returnCacheElseLoad).value

        #expect(Set(http.requestedURLs.map(\.absoluteString)) == [
            "https://api.weather.gov/alerts/active?zone=CAZ043",
            "https://api.weather.gov/alerts/active?point=32.8572,-117.2570",
        ])
        #expect(alerts.map(\.event) == ["Coastal Flood Advisory", "High Surf Advisory"])
        let surf = try #require(alerts.last)
        #expect(surf.kind == .highSurf)
        #expect(surf.level == .advisory)
        #expect(surf.start == pacific("2026-12-27 04:00"))
        // `ends`, not the much earlier `expires`.
        #expect(surf.end == pacific("2026-12-31 16:00"))
        #expect(surf.details.contains("minor coastal flooding expected due to tides"))
        #expect(surf.details.contains("\n\n"))
    }

    @Test("Alerts: a coastal advisory reaches a beach whose point NWS places in the ocean")
    func coastalAlertsAtOceanPoints() async throws {
        let http = StubHTTPClient { request in
            // What NWS really returned for Windansea on 25 Dec 2026, during the advisory.
            if request.url?.query()?.contains("point=") == true { return Data(#"{"features":[]}"#.utf8) }
            return try Fixtures.data(named: "nws-alerts-high-surf")
        }
        let windansea = try #require(BeachCatalog.beach(id: "windansea"))
        let alerts = try await repository(http).alerts(at: windansea.coordinate, policy: .returnCacheElseLoad).value
        #expect(alerts.map(\.event) == ["Coastal Flood Advisory", "High Surf Advisory"])
    }

    @Test("Alerts: if either check fails, the whole check fails", arguments: ["zone=", "point="])
    func partialFailure(failing: String) async {
        let http = StubHTTPClient { request in
            if request.url?.query()?.contains(failing) == true { throw URLError(.timedOut) }
            return try Fixtures.data(named: "nws-alerts-high-surf")
        }
        await #expect(throws: (any Error).self) {
            _ = try await repository(http).alerts(at: BeachCatalog.defaultBeach.coordinate, policy: .returnCacheElseLoad)
        }
    }

    @Test("Alerts: test messages are ignored, and expiry stands in for a missing end")
    func filtersTests() throws {
        func feature(_ id: String, status: String) -> String {
            #"{"properties":{"id":"\#(id)","event":"Tsunami Warning","status":"\#(status)","effective":"2026-12-25T12:00:00-08:00","expires":"2026-12-25T14:00:00-08:00"}}"#
        }
        let json = #"{"features":[\#(feature("a", status: "Test")),\#(feature("b", status: "Actual"))]}"#
        let alerts = try NWSSafetyRepository.decodeAlerts(Data(json.utf8))
        #expect(alerts.map(\.id) == ["b"])
        #expect(alerts.first?.start == pacific("2026-12-25 12:00"))
        #expect(alerts.first?.end == pacific("2026-12-25 14:00"))
    }

    @Test("Surf zone: reads San Diego's risk by day from the recorded forecast")
    func surfZone() async throws {
        let http = StubHTTPClient { _ in try Fixtures.data(named: "nws-surf-zone-high") }
        let forecast = try await repository(http).surfZone(policy: .returnCacheElseLoad).value
        #expect(forecast.periods == [
            .init(firstDay: pacific("2026-12-25 00:00"), lastDay: pacific("2026-12-26 00:00"), ripCurrentRisk: .high),
            .init(firstDay: pacific("2026-12-27 00:00"), lastDay: pacific("2026-12-27 00:00"), ripCurrentRisk: .high),
        ])
        #expect(forecast.ripCurrentRisk(onDayContaining: pacific("2026-12-26 13:00")) == .high)
        #expect(forecast.ripCurrentRisk(onDayContaining: pacific("2026-12-28 09:00")) == nil)
    }

    @Test("Surf zone: a forecast it can't read is an error, never 'no risk'")
    func unreadable() async {
        let http = StubHTTPClient { _ in Data(#"{"issuanceTime":"2026-12-25T20:22:00+00:00","productText":"CAZ552-\nnothing\n$$"}"#.utf8) }
        await #expect(throws: DecodingError.self) { _ = try await repository(http).surfZone(policy: .returnCacheElseLoad) }
    }

    @Test("Surf zone text: shared zones, unnamed days and risk ranges")
    func parserVariants() {
        let text = """
        CAZ552-043-261015-
        .TODAY...
        Rip Current Risk*.............Low.
        ...HIGH SURF ADVISORY FROM 4 AM SUNDAY...
        .TONIGHT AND SATURDAY...
        Rip Current Risk*.............Moderate to High.
        .MONDAY...
        Rip Current Risk*.............Moderate.
        $$
        """
        let periods = SurfZoneTextParser.periods(in: text, zone: "CAZ043", issuedAt: pacific("2026-12-25 10:00"))
        #expect(periods.map(\.ripCurrentRisk) == [.low, .high, .moderate])
        #expect(periods.map(\.lastDay) == [pacific("2026-12-25 00:00"), pacific("2026-12-26 00:00"), pacific("2026-12-28 00:00")])
        #expect(SurfZoneTextParser.periods(in: text, zone: "CAZ999", issuedAt: pacific("2026-12-25 10:00")).isEmpty)
    }

    @Test("Alerts are cached for 10 minutes, then an outage returns the old copy marked stale")
    func caching() async throws {
        let online = MutableFlag(true)
        let http = StubHTTPClient { _ in
            guard online.value else { throw URLError(.notConnectedToInternet) }
            return try Fixtures.data(named: "nws-alerts-high-surf")
        }
        let repository = repository(http)
        let coordinate = BeachCatalog.defaultBeach.coordinate
        _ = try await repository.alerts(at: coordinate, policy: .returnCacheElseLoad)
        clock.advance(by: 9 * 60)
        #expect(try await repository.alerts(at: coordinate, policy: .returnCacheElseLoad).origin == .cache)
        online.value = false
        clock.advance(by: 2 * 60)
        #expect(try await repository.alerts(at: coordinate, policy: .returnCacheElseLoad).origin == .staleCache)
    }
}

@Suite("Safety limits")
struct SafetyOutlookTests {
    let hour = pacific("2026-12-06 12:00")

    private func alert(_ event: String, severity: String = "Minor", start: String = "2026-12-06 00:00", end: String? = "2026-12-07 00:00") -> HazardAlert {
        HazardAlert(id: event, event: event, severity: severity, start: pacific(start), end: end.map(pacific), details: "", instruction: nil)
    }

    private func rip(_ risk: RipCurrentRisk) -> SurfZoneForecast {
        let day = pacific("2026-12-06 00:00")
        return SurfZoneForecast(issuedAt: day, periods: [.init(firstDay: day, lastDay: day, ripCurrentRisk: risk)])
    }

    @Test("Each hazard limits the activities it affects", arguments: [
        ("Tsunami Watch", BeachActivity.walk, 0),
        ("High Surf Warning", .surf, 20),
        ("High Surf Advisory", .swim, 30),
        ("High Surf Advisory", .surf, 55),
        ("High Surf Advisory", .walk, 100),
        ("Beach Hazards Statement", .family, 30),
        ("Rip Current Statement", .surf, 100),
        ("Coastal Flood Advisory", .tidePools, 50),
        ("Severe Thunderstorm Warning", .walk, 10),
        ("High Surf Watch", .swim, 100),
        ("Dense Fog Advisory", .swim, 100),
    ])
    func limits(event: String, activity: BeachActivity, expected: Int) {
        #expect(SafetyOutlook(alerts: [alert(event)]).scoreLimit(forHourStarting: hour, activity: activity) == expected)
    }

    @Test("Only hours the alert overlaps are limited")
    func timing() {
        let outlook = SafetyOutlook(alerts: [alert("High Surf Advisory", start: "2026-12-06 12:30", end: "2026-12-06 14:00")])
        let limits = ["11:00", "12:00", "13:00", "14:00"].map {
            outlook.scoreLimit(forHourStarting: pacific("2026-12-06 \($0)"), activity: .swim)
        }
        #expect(limits == [100, 30, 30, 100])
    }

    @Test("Rip current risk limits swimmers and families; an unknown risk limits nothing")
    func ripCurrents() {
        #expect(SafetyOutlook(surfZone: rip(.high)).scoreLimit(forHourStarting: hour, activity: .swim) == 30)
        #expect(SafetyOutlook(surfZone: rip(.moderate)).scoreLimit(forHourStarting: hour, activity: .family) == 79)
        #expect(SafetyOutlook(surfZone: rip(.low)).scoreLimit(forHourStarting: hour, activity: .swim) == 100)
        #expect(SafetyOutlook(surfZone: rip(.high)).scoreLimit(forHourStarting: hour, activity: .surf) == 100)
        #expect(SafetyOutlook().scoreLimit(forHourStarting: hour, activity: .swim) == 100)
    }

    @Test("On a calm day, high rip current risk leaves no best window for swimming")
    func noWindow() {
        let calm = HourlyConditions(time: hour, tideHeightMeters: 1, waveHeightMeters: 0.4, wavePeriodSeconds: 8, windSpeedKph: 5,
                                    airTemperatureCelsius: 24, waterTemperatureCelsius: 21, isDaylight: true)
        let scorer = BeachWindowScorer(activity: .swim)
        #expect(scorer.score([calm]).first?.value == 100)
        let limited = scorer.score([calm], safety: SafetyOutlook(surfZone: rip(.high)))
        #expect(limited.first?.value == 30)
        #expect(limited.first?.factors.contains(.safetyAlert) == true)
        #expect(scorer.bestWindow(in: limited) == nil)
    }
}

@Suite("Activities")
struct ActivityTests {
    private func value(_ activity: BeachActivity, tide: Double? = 1, waves: Double? = 0.5, period: Double = 14, wind: Double? = 5,
                       water: Double? = 20, uv: Double? = 3) -> Int? {
        BeachWindowScorer(activity: activity).score([
            HourlyConditions(time: pacific("2026-12-06 12:00"), tideHeightMeters: tide, waveHeightMeters: waves, wavePeriodSeconds: period,
                             windSpeedKph: wind, airTemperatureCelsius: 20, waterTemperatureCelsius: water, isDaylight: true, uvIndex: uv),
        ]).first?.value
    }

    @Test("Surfers want the waves that swimmers don't")
    func surfVersusSwim() throws {
        #expect(value(.surf, waves: 1.5) == 100)
        #expect(try #require(value(.swim, waves: 1.5)) < 60)
        #expect(value(.swim, waves: 0.4) == 100)
        #expect(try #require(value(.surf, waves: 0.4)) < 60)
        #expect(try #require(value(.surf, waves: 3.5)) < 60)
    }

    @Test("Tide pools need a low tide, not just the day's lowest")
    func tidePools() throws {
        #expect(value(.tidePools, tide: -0.1) == 100)
        #expect(try #require(value(.tidePools, tide: 0.75)) < 60)
    }

    @Test("Cold water and strong sun count against swimming and families")
    func waterAndSun() throws {
        #expect(try #require(value(.swim, water: 13)) < 100)
        #expect(try #require(value(.family, uv: 11)) < #require(value(.family, uv: 3)))
    }

    @Test("Without its essential input an activity isn't scored")
    func essentialInputs() {
        for activity in [BeachActivity.swim, .surf, .family] { #expect(value(activity, waves: nil) == nil) }
        #expect(value(.tidePools, tide: nil) == nil)
        #expect(value(.walk, waves: nil) != nil)
    }

    @MainActor
    @Test("The choice is saved, and defaults to walking")
    func store() throws {
        let suite = "ActivityTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ActivityStore(defaults: defaults).activity == .walk)
        ActivityStore(defaults: defaults).select(.surf)
        #expect(ActivityStore.stored(in: defaults) == .surf)
        defaults.set("kayak", forKey: ActivityStore.key)
        #expect(ActivityStore.stored(in: defaults) == .walk)
    }
}

@Suite("Beach report safety")
struct BeachReportSafetyTests {
    private func services(alertsFail: Bool = false) -> (CoastwatchServices, StubHTTPClient) {
        let http = StubHTTPClient { request in
            if alertsFail, request.url!.path().contains("/alerts/") { throw URLError(.timedOut) }
            return try Fixtures.data(named: FixtureHTTPClient.fixtureName(for: request.url!))
        }
        return (CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(Fixtures.referenceDate)), http)
    }

    @Test("Rescoring for another activity loads nothing")
    func rescoring() async {
        let (services, http) = services()
        let report = await services.forecast.report(for: BeachCatalog.defaultBeach)
        let count = http.requestCount
        let surf = report.rescored(for: .surf)
        #expect(surf.activity == .surf)
        #expect(surf.scores != report.scores)
        #expect(surf.ripCurrentRisk(at: Fixtures.referenceDate) == .low)
        #expect(surf.conditions.contains { ($0.uvIndex ?? 0) > 0 })
        #expect(http.requestCount == count)
    }

    @Test("An alerts outage still gives a report, marked as unverified")
    func outage() async {
        let report = await services(alertsFail: true).0.forecast.report(for: BeachCatalog.defaultBeach)
        #expect(report.alertsAreUnverified)
        #expect(!report.scores.isEmpty)
    }

    @Test("With safety turned off, nothing is requested or claimed")
    func turnedOff() async {
        let (services, http) = services()
        let report = await services.forecast.report(for: BeachCatalog.defaultBeach, includesSafety: false)
        #expect(!http.requestedURLs.contains { $0.host() == "api.weather.gov" })
        #expect(report.alerts == nil)
        #expect(!report.alertsAreUnverified)
    }
}
