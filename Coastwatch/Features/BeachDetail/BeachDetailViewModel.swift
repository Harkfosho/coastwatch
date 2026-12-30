import CoastwatchCore
import Foundation
import Observation

@MainActor
@Observable
final class BeachDetailViewModel {
    let beach: Beach
    private(set) var state: LoadState<BeachReport> = .idle {
        // Scoring a week takes work, so do it once per report and not on every redraw.
        didSet { weekOutlook = report?.weekOutlook() ?? [] }
    }
    private(set) var weekOutlook: [DayOutlook] = []
    /// The time under the user's finger on the tide chart.
    var selectedTime: Date?
    private(set) var isTrackingLowTide = false
    private(set) var liveActivityProblem: LiveActivityProblem?

    private let service: BeachForecastService
    private let flags: FeatureFlagStore
    private let activities: ActivityStore
    private let clock: any DateProviding
    private let liveActivities: (any LiveActivityControlling)?

    /// Live Activities stay active for at most 8 hours, so a low further away cannot be counted down.
    static let liveActivityHorizon: TimeInterval = 8 * 60 * 60

    enum LiveActivityProblem: Equatable {
        case disabled, tooFarAway, failed
    }

    init(beach: Beach, service: BeachForecastService, flags: FeatureFlagStore, activities: ActivityStore,
         clock: any DateProviding,
         liveActivities: (any LiveActivityControlling)? = nil) {
        self.beach = beach
        self.service = service
        self.flags = flags
        self.activities = activities
        self.clock = clock
        self.liveActivities = liveActivities
        self.isTrackingLowTide = liveActivities?.isTrackingLowTide(beachID: beach.id) ?? false
    }

    var now: Date { clock.now() }
    var report: BeachReport? { state.value }
    var showsScore: Bool { flags.isEnabled(.beachWindowScore) }

    func loadIfNeeded() async {
        guard state.isIdle else { return }
        state = .loading
        await load(.returnCacheElseLoad)
    }

    func refresh() async {
        await load(.reloadIgnoringCache)
    }

    func retry() async {
        state = .loading
        await load(.reloadIgnoringCache)
    }

    private func load(_ policy: RefreshPolicy) async {
        let report = await service.report(for: beach, activity: activity, includesSafety: showsSafety, policy: policy)
        // The activity may have changed while loading.
        apply(report.activity == activity ? report : report.rescored(for: activity))
    }

    // MARK: - Activity

    var showsActivities: Bool { showsScore && flags.isEnabled(.activityModes) }
    var activity: BeachActivity { showsActivities ? activities.activity : .walk }

    /// Shown with the score, which only knows the conditions.
    var unsuitableNote: LocalizedStringResource? {
        guard showsActivities, !beach.suits(activity) else { return nil }
        return activity == .tidePools
            ? "No tide pools are listed at this beach."
            : "This beach isn't a usual choice for this activity."
    }

    func select(_ activity: BeachActivity) {
        activities.select(activity)
        if let report { state = .loaded(report.rescored(for: activity)) }
    }

    // MARK: - Week outlook

    var showsWeekOutlook: Bool { showsScore && flags.isEnabled(.weekOutlook) }
    /// No day is the best one for an activity this beach doesn't suit.
    var bestOutlookDay: DayOutlook? { beach.suits(activity) ? weekOutlook.best : nil }

    // MARK: - Sharing

    var showsSharing: Bool { showsScore && flags.isEnabled(.planSharing) && report != nil }

    /// Today's best window and, with the week outlook on, one for each coming day that has one.
    func plansToShare() -> [BeachPlan] {
        let plans = report?.plans(now: now) ?? []
        return showsWeekOutlook ? plans : plans.filter { PacificTime.calendar.isDate($0.start, inSameDayAs: now) }
    }

    // MARK: - Safety

    var showsSafety: Bool { flags.isEnabled(.safetyAlerts) }
    var alerts: [HazardAlert] { report?.alerts(notEndedBy: now) ?? [] }
    var ripCurrentRisk: RipCurrentRisk? { report?.ripCurrentRisk(at: now) }
    var alertsAreUnverified: Bool { report?.alertsAreUnverified ?? false }
    /// Something to read before the score, so the card goes first.
    var safetyComesFirst: Bool { !alerts.isEmpty || ripCurrentRisk == .high || alertsAreUnverified || warnsAboutWater }
    private var warnsAboutWater: Bool { beach.hasPoorWaterHistory && activity.involvesWaterContact }

    /// Tides are the core of the screen: without them (and with nothing else) show the error.
    private func apply(_ report: BeachReport) {
        if case .failure(let failure) = report.tides,
           (try? report.marine.get()) == nil, (try? report.weather.get()) == nil {
            state = .failed(failure)
        } else {
            state = .loaded(report)
        }
    }

    // MARK: - Derived display data

    var tideForecast: TideForecast? { try? report?.tides.get().value }
    var todaysTidePoints: [TidePoint] { tideForecast?.points(onDayContaining: now) ?? [] }
    var todaysExtremes: [TideExtreme] { tideForecast?.extremes(onDayContaining: now) ?? [] }
    var nextExtreme: TideExtreme? { tideForecast?.nextExtreme(after: now) }
    var tideFailure: LoadFailure? { report.flatMap { if case .failure(let f) = $0.tides { f } else { nil } } }

    var currentConditions: HourlyConditions? { report?.conditions(at: now) }
    var currentScore: HourScore? { showsScore ? report?.score(at: now) : nil }
    /// Skips windows that are already over, like the widget and Siri. Alerts that have ended leave
    /// the feed, so earlier hours can also look better than they were.
    var bestWindow: BeachWindow? {
        guard showsScore, let report else { return nil }
        return BeachWindowScorer(activity: report.activity).bestWindow(in: report.scores, notBefore: now)
    }
    var daylightScores: [HourScore] { report?.scores.filter { !$0.factors.contains(.dark) } ?? [] }
    /// False once it's dark, or nearly. Read from the conditions because hours without enough data have no score.
    var hasDaylightLeft: Bool {
        report?.conditions.contains { $0.isDaylight && $0.time.addingTimeInterval(3_600) > now } ?? false
    }
    var conditionsUnavailable: Bool {
        guard let report else { return false }
        return (try? report.marine.get()) == nil && (try? report.weather.get()) == nil
    }

    var freshness: LocalizedStringResource? {
        freshnessText(fetchedAt: report?.oldestFetch, isStale: report?.isShowingStaleData ?? false)
    }

    /// Height at the scrubbed time, interpolated.
    var selectedHeight: Double? {
        selectedTime.flatMap { tideForecast?.height(at: $0) }
    }

    // MARK: - Low-tide Live Activity

    var nextLow: TideExtreme? { tideForecast?.nextExtreme(.low, after: now) }

    var showsLowTideCountdown: Bool {
        liveActivities != nil && flags.isEnabled(.lowTideLiveActivity) && nextLow != nil
    }

    func toggleLowTideCountdown() async {
        guard let liveActivities else { return }
        liveActivityProblem = nil
        if isTrackingLowTide {
            await liveActivities.endLowTide(beachID: beach.id)
            isTrackingLowTide = false
            return
        }
        guard let low = nextLow else { return }
        guard low.time.timeIntervalSince(now) <= Self.liveActivityHorizon else {
            liveActivityProblem = .tooFarAway
            return
        }
        do {
            try await liveActivities.startLowTide(beach: beach, low: low)
            isTrackingLowTide = true
        } catch LiveActivityError.disabled {
            liveActivityProblem = .disabled
        } catch {
            AppLog.navigation.error("Low-tide countdown failed: \(error.localizedDescription, privacy: .public)")
            liveActivityProblem = .failed
        }
    }
}
