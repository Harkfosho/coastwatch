import Foundation

/// A daylight low tide that uncovers the pools at one beach.
public struct TidePoolTime: Hashable, Identifiable, Sendable {
    /// What the beach forecast says about the low. Only near dates have one.
    public struct Conditions: Hashable, Sendable {
        /// The tide pool score for the hour of the low. Nil without wave data or once it's nearly dark.
        public let score: Int?
        /// Nil means unknown, never calm.
        public let waveHeightMeters: Double?
        /// Alerts already issued that overlap that hour, one per event.
        public let alerts: [HazardAlert]
        /// Nil means unknown, never low.
        public let ripCurrentRisk: RipCurrentRisk?
        /// True when a safety limit holds down the score.
        public let isLimitedBySafety: Bool
    }

    public let beach: Beach
    public let low: TideExtreme
    public let sunset: Date
    /// Nil when the date is past the end of the forecast.
    public let conditions: Conditions?

    /// The same as a low-tide alert for this low, so the two never both notify.
    public var id: String { LowTideAlert(beach: beach, low: low).id }

    /// About −1 ft or lower.
    public var isVeryLow: Bool { low.heightMeters <= -0.3 }

    /// Less than an hour of light is left after the low.
    public var isNearSunset: Bool { sunset.timeIntervalSince(low.time) < 3_600 }
}

/// Finds the upcoming lows worth planning a tide pool visit around.
public struct TidePoolPlanner: Sendable {
    /// Today and the 89 days after it.
    public static let daysAhead = 90
    /// The height at which the tide pool score is at its best.
    public static let maximumHeightMeters = 0.0

    public static let beaches = BeachCatalog.all.filter(\.amenities.tidePools)

    public init() {}

    /// Daylight lows after `now`, soonest first. `report` supplies the conditions for the days it covers.
    public func times(at beach: Beach, extremes: [TideExtreme], report: BeachReport, now: Date) -> [TidePoolTime] {
        let forecasts = report.forecastDays(for: .tidePools)
        return extremes
            .filter { $0.kind == .low && $0.heightMeters <= Self.maximumHeightMeters && $0.time > now }
            .sorted { $0.time < $1.time }
            .compactMap { low in
                guard let sun = SolarCalculator.sunTimes(onDayContaining: low.time, at: beach.coordinate),
                      low.time >= sun.sunrise, low.time <= sun.sunset else { return nil }
                let forecast = forecasts.first { PacificTime.calendar.isDate($0.day, inSameDayAs: low.time) }
                return TidePoolTime(beach: beach, low: low, sunset: sun.sunset,
                                    conditions: forecast.map { TidePoolTime.Conditions($0, at: low.time) })
            }
    }
}

extension TidePoolTime.Conditions {
    init(_ report: BeachReport, at time: Date) {
        let waves = report.conditions(at: time)?.waveHeightMeters
        let hour = report.score(at: time)
        // Tide alone would score well, but says nothing about whether the rocks are safe.
        score = waves == nil || hour?.factors.contains(.dark) == true ? nil : hour?.value
        waveHeightMeters = waves
        var events: Set<String> = []
        alerts = ((try? report.alerts?.get().value) ?? []).filter {
            $0.overlaps(from: time.addingTimeInterval(-3_600), to: time.addingTimeInterval(3_600)) && events.insert($0.event).inserted
        }
        ripCurrentRisk = report.ripCurrentRisk(at: time)
        isLimitedBySafety = hour?.factors.contains(.safetyAlert) == true
    }
}

/// A low the user asked to be reminded about.
public struct TidePoolReminder: Codable, Hashable, Identifiable, Sendable {
    /// How long before the low the reminder arrives.
    public static let leadTime: TimeInterval = 24 * 60 * 60

    public let beachID: String
    public let low: TideExtreme

    public init(beachID: String, low: TideExtreme) {
        self.beachID = beachID
        self.low = low
    }

    public init(_ time: TidePoolTime) {
        self.init(beachID: time.beach.id, low: time.low)
    }

    /// Nil if the beach has left the catalog.
    public var beach: Beach? { BeachCatalog.beach(id: beachID) }
    public var fireDate: Date { low.time.addingTimeInterval(-Self.leadTime) }
    /// Matches `TidePoolTime.id` and `LowTideAlert.id`.
    public var id: String { "lowtide.\(beachID).\(Int(low.time.timeIntervalSince1970))" }
}
