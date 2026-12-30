@testable import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@Suite("BeachPlan")
struct BeachPlanTests {
    private func report(alerts: [HazardAlert] = [], activity: BeachActivity = .walk) async -> BeachReport {
        let base = await Fixtures.services().forecast.report(for: BeachCatalog.defaultBeach)
        return BeachReport(beach: base.beach, day: base.day, tides: base.tides, marine: base.marine, weather: base.weather,
                           alerts: .success(Cached(value: alerts, fetchedAt: base.day, origin: .network)),
                           surfZone: base.surfZone, activity: activity)
    }

    @Test("Plans match the windows the week outlook shows, with today first")
    func matchesOutlook() async throws {
        let report = await report()
        let plans = report.plans(now: Fixtures.referenceDate)
        #expect(PacificTime.dayStamp(try #require(plans.first).start) == "20261206")
        #expect(plans.dropFirst().map(\.start) == report.weekOutlook().compactMap(\.bestWindow?.start))
        #expect(plans.dropFirst().map(\.end) == report.weekOutlook().compactMap(\.bestWindow?.end))
        #expect(Set(plans.map(\.id)).count == plans.count)
    }

    @Test("A window already under way starts now, without a low that has passed")
    func underWay() async throws {
        let now = pacific("2026-12-06 14:30")
        let plan = try #require(await report().plans(now: now).first)
        #expect(plan.start == now)
        #expect(plan.low == nil) // The low was at 2:04 PM.
    }

    @Test("Today is left out once its window is over")
    func todayOver() async {
        let plans = await report().plans(now: pacific("2026-12-06 21:00"))
        #expect(plans.allSatisfy { PacificTime.dayStamp($0.start) != "20261206" })
    }

    @Test("Keeps an alert from earlier the same day, but not one that has ended")
    func alerts() async throws {
        func alert(_ id: String, _ event: String, _ start: String, _ end: String) -> HazardAlert {
            HazardAlert(id: id, event: event, severity: "Minor", start: pacific(start), end: pacific(end), details: "", instruction: nil)
        }
        let plans = await report(alerts: [
            alert("a", "High Surf Advisory", "2026-12-08 04:00", "2026-12-08 08:00"),
            alert("b", "Wind Advisory", "2026-12-06 07:00", "2026-12-06 11:00"),
        ]).plans(now: Fixtures.referenceDate)
        func events(_ day: String) -> [String]? {
            plans.first { PacificTime.dayStamp($0.start) == day }?.conditions?.safety?.alerts.map(\.event)
        }
        #expect(events("20261206") == [])
        #expect(events("20261208") == ["High Surf Advisory"])
    }

    @Test("Without a forecast there is nothing to share")
    func noData() {
        let missing = LoadFailure(URLError(.notConnectedToInternet))
        let report = BeachReport(beach: BeachCatalog.defaultBeach, day: Fixtures.referenceDate,
                                 tides: .failure(missing), marine: .failure(missing), weather: .failure(missing))
        #expect(report.plans(now: Fixtures.referenceDate).isEmpty)
    }
}
