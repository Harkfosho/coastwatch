import Foundation

/// One of the coming days at a beach, summed up for the report's activity.
public struct DayOutlook: Hashable, Identifiable, Sendable {
    /// Midnight Pacific.
    public let day: Date
    public let bestWindow: BeachWindow?
    /// The best window's average or, without one, the best daylight hour. Nil without enough data.
    public let score: Int?
    /// True for water activities when rain is likely that day or in the three days before it.
    /// San Diego County advises staying out of the water for 72 hours after rain.
    public let mayHaveRunoff: Bool
    /// The lowest and highest waves in daylight.
    public let waveHeightMeters: ClosedRange<Double>?
    public let highTemperatureCelsius: Double?
    /// The highest chance of rain in any daylight hour, 0–100. It doesn't affect the score.
    public let rainChancePercent: Double?
    /// Alerts already issued that overlap the day's daylight, one per event.
    public let alerts: [HazardAlert]
    /// Nil means unknown, never low: the surf zone forecast only looks a day or two ahead.
    public let ripCurrentRisk: RipCurrentRisk?
    /// True when a safety limit holds down the score in any daylight hour.
    public let hasSafetyLimit: Bool
    /// True when a safety limit applies and no good window is left.
    public var isLimitedBySafety: Bool { hasSafetyLimit && bestWindow == nil }

    public var id: Date { day }

    /// From this chance, rain is treated as likely.
    static let likelyRainChance = 50.0

    public var isRainLikely: Bool { (rainChancePercent ?? 0) >= Self.likelyRainChance }

    /// Sums up the report's own day. `followsRain` is whether rain is likely in the three days before it.
    init(_ report: BeachReport, followsRain: Bool) {
        let daylight = report.conditions.filter(\.isDaylight)
        let scores = report.scores.filter { !$0.factors.contains(.dark) }
        let waves = daylight.compactMap(\.waveHeightMeters)
        var events: Set<String> = []

        day = PacificTime.calendar.startOfDay(for: report.day)
        bestWindow = report.bestWindow
        score = report.bestWindow?.averageScore ?? scores.map(\.value).max()
        waveHeightMeters = waves.min().flatMap { low in waves.max().map { low...$0 } }
        highTemperatureCelsius = daylight.compactMap(\.airTemperatureCelsius).max()
        rainChancePercent = daylight.compactMap(\.rainChancePercent).max()
        // Rain in the night still runs off, so this looks at the whole day.
        mayHaveRunoff = report.activity.involvesWaterContact && (followsRain || report.isRainLikely)
        alerts = ((try? report.alerts?.get().value) ?? []).filter { alert in
            daylight.contains { alert.overlaps(from: $0.time, to: $0.time.addingTimeInterval(3_600)) }
                && events.insert(alert.event).inserted
        }
        ripCurrentRisk = report.ripCurrentRisk(at: report.day)
        hasSafetyLimit = scores.contains { $0.factors.contains(.safetyAlert) }
    }
}

extension BeachReport {
    /// The seven days after the report's day, scored like today from data already loaded.
    public func weekOutlook() -> [DayOutlook] {
        forecastDaysWithRain(for: activity).dropFirst().map { DayOutlook($0.report, followsRain: $0.followsRain) }
    }

    /// The forecast days, today first, each with whether rain is likely in the three days before it.
    func forecastDaysWithRain(for activity: BeachActivity) -> [(report: BeachReport, followsRain: Bool)] {
        let reports = forecastDays(for: activity)
        return reports.indices.map { index in
            (reports[index], reports[max(0, index - 3)..<index].contains(where: \.isRainLikely))
        }
    }

    /// A report for each day the forecast covers, today first, without another request.
    func forecastDays(for activity: BeachActivity) -> [BeachReport] {
        let calendar = PacificTime.calendar
        let today = calendar.startOfDay(for: day)
        return (0..<PacificTime.forecastDays)
            .compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .map { BeachReport(beach: beach, day: $0, tides: tides, marine: marine, weather: weather,
                               alerts: alerts, surfZone: surfZone, activity: activity) }
    }

    /// At any hour, day or night.
    fileprivate var isRainLikely: Bool {
        conditions.contains { ($0.rainChancePercent ?? 0) >= DayOutlook.likelyRainChance }
    }
}

extension Collection where Element == DayOutlook {
    /// The day with the best window: highest score, then the earliest, whose forecast is surest.
    /// Never a day with a safety limit: the hour after an advisory ends can score well, but isn't
    /// worth planning around. Never a day with likely rain or, for water activities, runoff.
    public var best: DayOutlook? {
        filter { $0.bestWindow != nil && !$0.hasSafetyLimit && !$0.isRainLikely && !$0.mayHaveRunoff }.max { lhs, rhs in
            let (a, b) = (lhs.score ?? 0, rhs.score ?? 0)
            return a == b ? lhs.day > rhs.day : a < b
        }
    }
}
