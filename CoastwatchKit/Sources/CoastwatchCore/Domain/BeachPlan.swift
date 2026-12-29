import Foundation

/// A beach and a time worth going, with the forecast behind it, ready to send to someone.
public struct BeachPlan: Hashable, Identifiable, Sendable {
    /// The forecast for the plan's time. Nil values are unknown, never calm or safe.
    public struct Conditions: Hashable, Sendable {
        public let score: Int?
        public let waveHeightMeters: ClosedRange<Double>?
        /// The strongest wind in the window. Nil for a low tide.
        public let windSpeedKph: Double?
        public let highTemperatureCelsius: Double?
        public let rainChancePercent: Double?
        public let mayHaveRunoff: Bool
        public let isLimitedBySafety: Bool
        public let safety: Safety?
        /// When the oldest part of the forecast was downloaded.
        public let forecastTime: Date?
    }

    /// Nil in `Conditions` when safety information is turned off.
    public struct Safety: Hashable, Sendable {
        public let alerts: [HazardAlert]
        public let ripCurrentRisk: RipCurrentRisk?
        /// Alerts couldn't be loaded, or only an old copy could.
        public let isUnverified: Bool
    }

    public let beach: Beach
    public let activity: BeachActivity
    public let start: Date
    /// Nil when the plan is for a low tide rather than a window.
    public let end: Date?
    /// The low tide the plan is for, or one that falls in the window.
    public let low: TideExtreme?
    /// Nil when the date is past the end of the forecast.
    public let conditions: Conditions?

    public var id: String { "\(beach.id).\(activity.rawValue).\(Int(start.timeIntervalSince1970))" }

    /// A plan for a tide pool visit. `forecastTime` is when the beach forecast was downloaded, and
    /// `includesSafety` is false when safety information is turned off.
    public init(_ time: TidePoolTime, forecastTime: Date?, includesSafety: Bool, alertsAreUnverified: Bool) {
        beach = time.beach
        activity = .tidePools
        start = time.low.time
        end = nil
        low = time.low
        conditions = time.conditions.map {
            Conditions(score: $0.score, waveHeightMeters: $0.waveHeightMeters.map { $0...$0 }, windSpeedKph: nil,
                       highTemperatureCelsius: nil, rainChancePercent: nil, mayHaveRunoff: false,
                       isLimitedBySafety: $0.isLimitedBySafety,
                       safety: includesSafety ? Safety(alerts: $0.alerts, ripCurrentRisk: $0.ripCurrentRisk,
                                                       isUnverified: alertsAreUnverified) : nil,
                       forecastTime: forecastTime)
        }
    }

    /// Nil when the report's day has no good window left after `now`.
    init?(_ report: BeachReport, followsRain: Bool, now: Date) {
        guard let window = BeachWindowScorer(activity: report.activity).bestWindow(in: report.scores, notBefore: now) else { return nil }
        // Nobody can join the part of today's window that has gone by.
        let begin = max(window.start, now)
        let hours = report.conditions.filter { $0.time.addingTimeInterval(3_600) > begin && $0.time < window.end }
        let waves = hours.compactMap(\.waveHeightMeters)
        // The whole day's alerts: one that ends just before the window still matters to a plan.
        let day = DayOutlook(report, followsRain: followsRain)
        beach = report.beach
        activity = report.activity
        start = begin
        end = window.end
        low = (try? report.tides.get().value)?.extremes(onDayContaining: begin)
            .first { $0.kind == .low && $0.time >= begin && $0.time <= window.end }
        conditions = Conditions(
            score: window.averageScore,
            waveHeightMeters: waves.min().flatMap { low in waves.max().map { low...$0 } },
            windSpeedKph: hours.compactMap(\.windSpeedKph).max(),
            highTemperatureCelsius: hours.compactMap(\.airTemperatureCelsius).max(),
            rainChancePercent: hours.compactMap(\.rainChancePercent).max(),
            mayHaveRunoff: day.mayHaveRunoff,
            isLimitedBySafety: false,
            safety: report.alerts == nil ? nil : Safety(alerts: day.alerts.filter { !$0.hasEnded(by: now) },
                                                        ripCurrentRisk: day.ripCurrentRisk,
                                                        isUnverified: report.alertsAreUnverified),
            forecastTime: report.oldestFetch
        )
    }
}

extension BeachReport {
    /// A plan for the best window of each day that still has one, today first.
    public func plans(now: Date) -> [BeachPlan] {
        forecastDaysWithRain(for: activity).compactMap { BeachPlan($0.report, followsRain: $0.followsRain, now: now) }
    }
}
