import CoastwatchCore
import Foundation
import Observation

@MainActor
@Observable
final class BeachDetailViewModel {
    let beach: Beach
    private(set) var state: LoadState<BeachReport> = .idle
    /// The time under the user's finger on the tide chart.
    var selectedTime: Date?
    private(set) var isTrackingLowTide = false
    private(set) var liveActivityProblem: LiveActivityProblem?

    private let service: BeachForecastService
    private let flags: FeatureFlagStore
    private let clock: any DateProviding
    private let liveActivities: (any LiveActivityControlling)?

    /// Live Activities stay active for at most 8 hours, so a low further away cannot be counted down.
    static let liveActivityHorizon: TimeInterval = 8 * 60 * 60

    enum LiveActivityProblem: Equatable {
        case disabled, tooFarAway, failed
    }

    init(beach: Beach, service: BeachForecastService, flags: FeatureFlagStore, clock: any DateProviding,
         liveActivities: (any LiveActivityControlling)? = nil) {
        self.beach = beach
        self.service = service
        self.flags = flags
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
        apply(await service.report(for: beach))
    }

    func refresh() async {
        apply(await service.report(for: beach, policy: .reloadIgnoringCache))
    }

    func retry() async {
        state = .loading
        apply(await service.report(for: beach, policy: .reloadIgnoringCache))
    }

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
    var bestWindow: BeachWindow? { showsScore ? report?.bestWindow : nil }
    var daylightScores: [HourScore] { report?.scores.filter { !$0.factors.contains(.dark) } ?? [] }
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
