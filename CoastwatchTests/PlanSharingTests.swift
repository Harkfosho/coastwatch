@testable import Coastwatch
import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing
import UIKit

@MainActor
@Suite("Plan sharing")
struct PlanSharingTests {
    private let now = Fixtures.referenceDate

    private func report(_ beachID: String = "la-jolla-shores", activity: BeachActivity = .walk, includesSafety: Bool = true,
                        http: any HTTPClient = FixtureHTTPClient()) async throws -> BeachReport {
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(now))
        return await services.forecast.report(for: try #require(BeachCatalog.beach(id: beachID)), activity: activity, includesSafety: includesSafety)
    }

    private func lows(http: any HTTPClient = FixtureHTTPClient()) async throws -> [TidePoolTime] {
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(now))
        let beach = try #require(BeachCatalog.beach(id: "swamis"))
        let extremes = try await services.tides.extremes(for: beach.tideStation, startingOn: now, days: 90, policy: .returnCacheElseLoad).value
        return TidePoolPlanner().times(at: beach, extremes: extremes, report: try await report("swamis", activity: .tidePools, http: http), now: now)
    }

    @Test("The text has the beach, day, time, score, how old the forecast is, and where to get the app")
    func text() async throws {
        let plan = try #require(try await report().plans(now: now).first)
        #expect(plan.message.contains("La Jolla Shores"))
        #expect(plan.message.contains(Format.weekdayAndDate(plan.start)))
        #expect(plan.message.contains(plan.timeText))
        #expect(plan.message.contains("/100"))
        #expect(plan.message.contains("Forecast from \(Format.dayAndTime(now))"))
        #expect(plan.message.contains(BeachPlan.appStoreURL.absoluteString))
    }

    @Test("An unchecked alert feed and an unknown rip current risk are both stated")
    func unknowns() async throws {
        let plans = try await report(http: HazardFixtureClient(alertsFail: true)).plans(now: now)
        #expect(!plans.isEmpty)
        #expect(plans.allSatisfy { $0.warnings.contains("Couldn't check for current alerts.") })
        let last = try #require(plans.last)
        #expect(last.conditions?.safety?.ripCurrentRisk == nil)
        #expect(last.notes.contains("Rip current risk isn't known yet."))
    }

    @Test("A beach that is often closed says so on every plan")
    func closures() async throws {
        let plans = try await report("imperial-beach").plans(now: now)
        #expect(!plans.isEmpty)
        #expect(plans.allSatisfy { plan in plan.warnings.contains { $0.contains("Often closed for sewage") } })
    }

    @Test("With safety information off, the plan claims nothing about it")
    func safetyOff() async throws {
        let plan = try #require(try await report(includesSafety: false).plans(now: now).first)
        #expect(plan.conditions?.safety == nil)
        #expect(!plan.summary.localizedCaseInsensitiveContains("rip current"))
    }

    @Test("A low past the forecast shares only the tide, and says the rest isn't known")
    func laterLow() async throws {
        let time = try #require(try await lows().last)
        let plan = BeachPlan(time, forecastTime: now, includesSafety: true, alertsAreUnverified: false)
        #expect(plan.conditions == nil)
        #expect(plan.details == ["Tide \(Format.height(time.low.heightMeters))"])
        #expect(plan.notes.first?.contains("Only the tide is known") == true)
        #expect(!plan.summary.contains("/100"))
    }

    @Test("A low during a hazard carries its warnings")
    func hazardousLow() async throws {
        let times = try await lows(http: HazardFixtureClient(alertsFail: true))
        let time = try #require(times.first { $0.conditions != nil })
        let plan = BeachPlan(time, forecastTime: now, includesSafety: true, alertsAreUnverified: true)
        #expect(plan.warnings.contains("Couldn't check for current alerts."))
    }

    @Test("The card is drawn as a PNG, three pixels to a point")
    func image() async throws {
        let plan = try #require(try await report().plans(now: now).first)
        let card = try #require(BeachPlanImage(plan))
        #expect(try #require(UIImage(data: card.png)).cgImage?.width == 1_080)
    }

    @Test("Offers only today when the week outlook is off, and nothing when sharing is off")
    func flags() async throws {
        func viewModel(_ values: [FeatureFlag: Bool]) async -> BeachDetailViewModel {
            let services = Fixtures.services()
            let viewModel = BeachDetailViewModel(beach: BeachCatalog.defaultBeach, service: services.forecast, flags: makeFlags(values),
                                                 activities: ActivityStore(defaults: freshDefaults()), clock: services.clock)
            await viewModel.loadIfNeeded()
            return viewModel
        }
        let all = await viewModel([:])
        #expect(all.showsSharing)
        #expect(all.plansToShare().count > 1)
        #expect(await viewModel([.weekOutlook: false]).plansToShare().count == 1)
        #expect(await !viewModel([.planSharing: false]).showsSharing)
        #expect(await !viewModel([.beachWindowScore: false]).showsSharing)
    }
}
