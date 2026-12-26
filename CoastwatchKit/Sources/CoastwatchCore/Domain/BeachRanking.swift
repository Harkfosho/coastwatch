import Foundation

/// The beaches worth going to for the rest of today, best first.
public struct BeachRanking: Sendable {
    public struct Pick: Hashable, Identifiable, Sendable {
        public let beach: Beach
        /// The best stretch still ahead, including the current hour.
        public let window: BeachWindow
        public var id: String { beach.id }
    }

    /// Only beaches with a good window left. Ordered by average score, then longer window,
    /// then the order the reports came in.
    public let picks: [Pick]
    /// False when none of the beaches suit the activity, whatever the conditions.
    public let hasSuitableBeaches: Bool
    /// False once it's dark, or nearly, everywhere.
    public let hasDaylightLeft: Bool
    /// True when the activity's essential data was missing for every beach.
    public let isMissingData: Bool
    /// True when at least one beach has no good window because of a safety limit.
    public let isLimitedBySafety: Bool
    /// True when any beach's weather alerts couldn't be checked.
    public let alertsAreUnverified: Bool
    /// Alerts in effect now at any beach, one per event. Shown even when they don't limit the
    /// activity, so a high score never appears without them.
    public let activeAlerts: [HazardAlert]
    public let hasHighRipCurrentRisk: Bool

    /// Beaches that don't suit their report's activity are left out.
    public init(reports allReports: [BeachReport], now: Date) {
        let reports = allReports.filter { $0.beach.suits($0.activity) }
        var picks: [Pick] = []
        var hasDaylightLeft = false
        var isLimitedBySafety = false

        for report in reports {
            let remaining = report.scores.filter { $0.time.addingTimeInterval(3_600) > now && !$0.factors.contains(.dark) }
            if !remaining.isEmpty { hasDaylightLeft = true }
            if let window = BeachWindowScorer(activity: report.activity).bestWindow(in: remaining) {
                picks.append(Pick(beach: report.beach, window: window))
            } else if remaining.contains(where: { $0.factors.contains(.safetyAlert) }) {
                isLimitedBySafety = true
            }
        }

        // `sorted` isn't guaranteed to be stable, so ties fall back to the original position.
        self.picks = picks.enumerated().sorted { lhs, rhs in
            let (a, b) = (lhs.element.window, rhs.element.window)
            if a.averageScore != b.averageScore { return a.averageScore > b.averageScore }
            let (lengthA, lengthB) = (a.end.timeIntervalSince(a.start), b.end.timeIntervalSince(b.start))
            if lengthA != lengthB { return lengthA > lengthB }
            return lhs.offset < rhs.offset
        }.map(\.element)
        self.hasSuitableBeaches = !reports.isEmpty
        self.hasDaylightLeft = hasDaylightLeft
        // Night hours are always scored, so a report with only those had nothing to go on by day.
        self.isMissingData = !reports.isEmpty && !reports.contains { report in report.scores.contains { !$0.factors.contains(.dark) } }
        self.isLimitedBySafety = isLimitedBySafety
        self.alertsAreUnverified = reports.contains(where: \.alertsAreUnverified)
        var events: Set<String> = []
        self.activeAlerts = reports
            .flatMap { $0.alerts(notEndedBy: now) }
            .filter { $0.start <= now && events.insert($0.event).inserted }
        self.hasHighRipCurrentRisk = reports.contains { $0.ripCurrentRisk(at: now) == .high }
    }
}
