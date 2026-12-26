@testable import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@Suite("Beach ranking")
struct BeachRankingTests {
    private func beach(_ id: String) -> Beach { BeachCatalog.beach(id: id)! }

    /// A day with the given wave height in every daylight hour, and safety turned on.
    private func report(_ id: String, waves: Double?, activity: BeachActivity = .swim, alerts: [HazardAlert] = [],
                        ripRisk: RipCurrentRisk = .low) -> BeachReport {
        let day = pacific("2026-12-06 12:00")
        func loaded<V: Sendable>(_ value: V) -> Result<Cached<V>, LoadFailure> {
            .success(Cached(value: value, fetchedAt: day, origin: .network))
        }
        let hours = PacificTime.hours(ofDayContaining: day)
        return BeachReport(
            beach: beach(id), day: day,
            tides: .failure(LoadFailure(kind: .offline, detail: "")),
            marine: loaded(MarineForecast(hours: hours.map {
                MarineHour(time: $0, waveHeightMeters: waves, wavePeriodSeconds: 8, waveDirectionDegrees: 270, waterTemperatureCelsius: 20)
            })),
            weather: loaded(WeatherForecast(
                hours: hours.map { WeatherHour(time: $0, airTemperatureCelsius: 20, windSpeedKph: 5) },
                sunTimes: [SunTimes(sunrise: pacific("2026-12-06 06:37"), sunset: pacific("2026-12-06 16:42"))]
            )),
            alerts: loaded(alerts),
            surfZone: loaded(SurfZoneForecast(issuedAt: day, periods: [
                .init(firstDay: pacific("2026-12-06 00:00"), lastDay: pacific("2026-12-06 00:00"), ripCurrentRisk: ripRisk),
            ])),
            activity: activity
        )
    }

    @Test("Better conditions come first, and beaches without a good window are left out")
    func order() {
        let ranking = BeachRanking(reports: [
            report("torrey-pines", waves: 0.9), report("la-jolla-shores", waves: 1.9), report("ocean-beach", waves: 0.5),
        ], now: pacific("2026-12-06 12:00"))
        #expect(ranking.picks.map(\.beach.id) == ["ocean-beach", "torrey-pines"])
        #expect(!ranking.isLimitedBySafety)
    }

    @Test("Equal beaches keep their original order")
    func ties() {
        let ids = ["torrey-pines", "la-jolla-shores", "ocean-beach"]
        let ranking = BeachRanking(reports: ids.map { report($0, waves: 0.5) }, now: pacific("2026-12-06 12:00"))
        #expect(ranking.picks.map(\.beach.id) == ids)
    }

    @Test("Only the hours still ahead count")
    func remainingHours() throws {
        let afternoon = BeachRanking(reports: [report("ocean-beach", waves: 0.5)], now: pacific("2026-12-06 14:20"))
        #expect(try #require(afternoon.picks.first).window.start == pacific("2026-12-06 14:00"))
        #expect(afternoon.hasDaylightLeft)

        let evening = BeachRanking(reports: [report("ocean-beach", waves: 0.5)], now: pacific("2026-12-06 19:00"))
        #expect(evening.picks.isEmpty)
        #expect(!evening.hasDaylightLeft)
        #expect(!evening.isMissingData)
    }

    @Test("Beaches with a poor water record are never recommended for the water, but can be for a walk",
          arguments: ["imperial-beach", "silver-strand", "coronado", "la-jolla-cove"])
    func poorWaterHistory(id: String) {
        let now = pacific("2026-12-06 12:00")
        for activity in BeachActivity.allCases where activity.involvesWaterContact {
            #expect(BeachRanking(reports: [report(id, waves: activity == .surf ? 1.5 : 0.4, activity: activity)], now: now).picks.isEmpty)
        }
        let swim = BeachRanking(reports: [report(id, waves: 0.4)], now: now)
        #expect(swim.isLimitedBySafety)
        #expect(BeachRanking(reports: [report(id, waves: 0.4, activity: .walk)], now: now).picks.count == 1)
    }

    @Test("Hazards are reported even when they don't limit the activity, once per event and only while in effect")
    func hazardsAlongsidePicks() {
        func alert(_ event: String, from start: String) -> HazardAlert {
            HazardAlert(id: event, event: event, severity: "Minor", start: pacific(start), end: nil, details: "", instruction: nil)
        }
        let alerts = [alert("Coastal Flood Advisory", from: "2026-12-06 08:00"), alert("High Surf Advisory", from: "2026-12-07 04:00")]
        let ranking = BeachRanking(reports: ["windansea", "ocean-beach"].map {
            report($0, waves: 1.5, activity: .surf, alerts: alerts, ripRisk: .high)
        }, now: pacific("2026-12-06 12:00"))
        #expect(ranking.picks.count == 2)
        #expect(ranking.hasHighRipCurrentRisk)
        #expect(ranking.activeAlerts.map(\.event) == ["Coastal Flood Advisory"])
    }

    @Test("Beaches that don't suit the activity are left out")
    func unsuitable() {
        let now = pacific("2026-12-06 12:00")
        func picks(_ activity: BeachActivity, waves: Double) -> [String] {
            BeachRanking(reports: ["swamis", "tide-beach", "la-jolla-cove", "mission-beach"].map {
                report($0, waves: waves, activity: activity)
            }, now: now).picks.map(\.beach.id)
        }
        #expect(picks(.swim, waves: 0.4) == ["tide-beach", "mission-beach"])
        #expect(picks(.family, waves: 0.4) == ["mission-beach"])
        #expect(!picks(.surf, waves: 1.5).contains("la-jolla-cove"))
        #expect(BeachCatalog.all.filter { $0.suits(.tidePools) }.map(\.id) == ["swamis", "tide-beach", "ocean-beach"])

        let none = BeachRanking(reports: [report("mission-beach", waves: 0.4, activity: .tidePools)], now: now)
        #expect(!none.hasSuitableBeaches)
        #expect(!none.isMissingData)
    }

    @Test("Missing data is reported as missing, not as a bad day")
    func missingData() {
        let ranking = BeachRanking(reports: [report("ocean-beach", waves: nil)], now: pacific("2026-12-06 12:00"))
        #expect(ranking.picks.isEmpty)
        #expect(ranking.isMissingData)
    }

    @Test("Loading every beach shares requests for tide stations and the surf forecast, and keeps the order")
    func sharedRequests() async {
        let http = SlowFixtureClient()
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(Fixtures.referenceDate))
        let reports = await services.forecast.reports(for: BeachCatalog.all)
        #expect(reports.map(\.beach) == BeachCatalog.all)
        // Per beach: marine, weather and alerts. Shared: hourly and hi/lo tides for 3 stations, the coast's alerts and the surf forecast.
        #expect(await http.log.urls.count == BeachCatalog.all.count * 3 + 3 * 2 + 2)
    }
}

/// Fixtures with a short delay, so simultaneous requests really do overlap.
private struct SlowFixtureClient: HTTPClient {
    let log = RequestLog()
    private let fixtures: FixtureHTTPClient

    init() { fixtures = FixtureHTTPClient(log: log) }

    func data(for request: URLRequest) async throws -> Data {
        let data = try await fixtures.data(for: request)
        try await Task.sleep(for: .milliseconds(100))
        return data
    }
}
