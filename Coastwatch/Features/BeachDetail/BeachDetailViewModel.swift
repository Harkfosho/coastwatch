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

    private let service: BeachForecastService
    private let flags: FeatureFlagStore
    private let clock: any DateProviding

    init(beach: Beach, service: BeachForecastService, flags: FeatureFlagStore, clock: any DateProviding) {
        self.beach = beach
        self.service = service
        self.flags = flags
        self.clock = clock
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
}
