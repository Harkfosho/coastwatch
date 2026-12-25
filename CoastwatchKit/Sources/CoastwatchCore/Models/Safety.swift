import Foundation

/// A National Weather Service alert in effect, or about to be, at a beach.
public struct HazardAlert: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        case tsunami, highSurf, ripCurrent, coastalFlood, thunderstorm, wind, other
    }

    public enum Level: Hashable, Sendable {
        case warning, advisory, watch, statement
    }

    public let id: String
    /// The NWS product name, for example "High Surf Advisory".
    public let event: String
    public let severity: String
    public let start: Date
    /// Nil when NWS gives no end time; the alert then counts until it leaves the feed.
    public let end: Date?
    public let details: String
    public let instruction: String?

    public init(id: String, event: String, severity: String, start: Date, end: Date?, details: String, instruction: String?) {
        self.id = id
        self.event = event
        self.severity = severity
        self.start = start
        self.end = end
        self.details = details
        self.instruction = instruction
    }

    public var kind: Kind {
        let name = event.lowercased()
        if name.contains("tsunami") { return .tsunami }
        if name.contains("surf") { return .highSurf }
        if name.contains("rip current") || name.contains("beach hazard") { return .ripCurrent }
        if name.contains("coastal flood") || name.contains("storm surge") { return .coastalFlood }
        if name.contains("thunderstorm") || name.contains("tornado") { return .thunderstorm }
        if name.contains("wind") { return .wind }
        return .other
    }

    public var level: Level {
        let name = event.lowercased()
        if name.hasSuffix("warning") { return .warning }
        if name.hasSuffix("advisory") { return .advisory }
        if name.hasSuffix("watch") { return .watch }
        return .statement
    }

    public func hasEnded(by date: Date) -> Bool {
        end.map { $0 <= date } ?? false
    }

    /// Whether the alert is in effect at any point in `[from, to)`.
    public func overlaps(from: Date, to: Date) -> Bool {
        start < to && !hasEnded(by: from)
    }
}

public enum RipCurrentRisk: Int, Codable, Comparable, Sendable {
    case low, moderate, high

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The rip current part of the NWS Surf Zone Forecast for the San Diego County coast.
public struct SurfZoneForecast: Codable, Hashable, Sendable {
    public struct Period: Codable, Hashable, Sendable {
        /// Midnight Pacific on the first and last days covered, inclusive.
        public let firstDay: Date
        public let lastDay: Date
        public let ripCurrentRisk: RipCurrentRisk

        public init(firstDay: Date, lastDay: Date, ripCurrentRisk: RipCurrentRisk) {
            self.firstDay = firstDay
            self.lastDay = lastDay
            self.ripCurrentRisk = ripCurrentRisk
        }
    }

    public let issuedAt: Date
    public let periods: [Period]

    public init(issuedAt: Date, periods: [Period]) {
        self.issuedAt = issuedAt
        self.periods = periods
    }

    /// The highest risk forecast for that day, or nil when the forecast doesn't cover it.
    /// Nil means unknown, never low.
    public func ripCurrentRisk(onDayContaining date: Date) -> RipCurrentRisk? {
        let day = PacificTime.calendar.startOfDay(for: date)
        return periods.filter { $0.firstDay <= day && day <= $0.lastDay }.map(\.ripCurrentRisk).max()
    }
}

/// The safety information that can limit a score. Empty when nothing is known.
public struct SafetyOutlook: Hashable, Sendable {
    public let alerts: [HazardAlert]
    public let surfZone: SurfZoneForecast?
    /// See `Beach.hasFrequentClosures`.
    public let hasFrequentClosures: Bool

    public init(alerts: [HazardAlert] = [], surfZone: SurfZoneForecast? = nil, hasFrequentClosures: Bool = false) {
        self.hasFrequentClosures = hasFrequentClosures
        self.alerts = alerts
        self.surfZone = surfZone
    }

    /// The highest score this hour may reach for `activity`. 100 means no limit.
    ///
    /// Watches don't limit anything (except for tsunamis): the hazard isn't expected yet, and
    /// the screen still shows them.
    public func scoreLimit(forHourStarting hour: Date, activity: BeachActivity) -> Int {
        let hourEnd = hour.addingTimeInterval(3_600)
        let alertLimits = alerts
            .filter { $0.overlaps(from: hour, to: hourEnd) }
            .map { Self.limit(for: $0, activity: activity) }
        let ripLimit = Self.limit(for: surfZone?.ripCurrentRisk(onDayContaining: hour), activity: activity)
        // Just below "good", so the hour is never recommended.
        let closureLimit = hasFrequentClosures && activity.involvesWaterContact ? 55 : 100
        return min(ripLimit, closureLimit, alertLimits.min() ?? 100)
    }

    private static func limit(for alert: HazardAlert, activity: BeachActivity) -> Int {
        if alert.kind == .tsunami { return 0 }
        guard alert.level != .watch else { return 100 }
        let entersWater = activity == .swim || activity == .family

        switch alert.kind {
        case .tsunami:
            return 0
        case .thunderstorm:
            return 10
        case .highSurf:
            if alert.level == .warning { return 20 }
            switch activity {
            case .swim, .family, .tidePools: return 30
            case .surf: return 55
            case .walk: return 100
            }
        case .ripCurrent:
            return entersWater ? 30 : 100
        case .coastalFlood:
            if alert.level == .warning { return 20 }
            return activity == .surf || activity == .swim ? 100 : 50
        case .wind:
            return alert.level == .warning ? 30 : 100
        case .other:
            return ["Severe", "Extreme"].contains(alert.severity) ? 40 : 100
        }
    }

    private static func limit(for risk: RipCurrentRisk?, activity: BeachActivity) -> Int {
        guard activity == .swim || activity == .family else { return 100 }
        switch risk {
        case .high: return 30
        // Good conditions can still be "Good", but never "Great".
        case .moderate: return 79
        case .low, nil: return 100
        }
    }
}
