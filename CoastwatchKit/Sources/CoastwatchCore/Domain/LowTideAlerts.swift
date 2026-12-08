import Foundation

public struct LowTideAlertSettings: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    /// Alert for lows at or below this height, in metres above MLLW. Negative tides expose the most reef.
    public var thresholdMeters: Double
    public var beachID: String

    public init(isEnabled: Bool = false, thresholdMeters: Double = -0.15, beachID: String = BeachCatalog.defaultBeach.id) {
        self.isEnabled = isEnabled
        self.thresholdMeters = thresholdMeters
        self.beachID = beachID
    }

    /// About −1 ft, −0.5 ft and 0 ft.
    public static let thresholdOptions: [Double] = [-0.3, -0.15, 0.0]

    /// The chosen beach, or the default if the saved ID is no longer in the catalog.
    public var beach: Beach {
        BeachCatalog.beach(id: beachID) ?? BeachCatalog.defaultBeach
    }
}

/// A daylight low tide worth a notification.
public struct LowTideAlert: Hashable, Sendable {
    public let beach: Beach
    public let low: TideExtreme

    public init(beach: Beach, low: TideExtreme) {
        self.beach = beach
        self.low = low
    }

    /// Stable across checks, so the same low never notifies twice.
    public var id: String {
        "lowtide.\(beach.id).\(Int(low.time.timeIntervalSince1970))"
    }
}

/// Decides which upcoming low tides deserve a notification. Pure, so the rules are unit tested
/// without notifications or background tasks.
public struct LowTideAlertEvaluator: Sendable {
    /// How far ahead a low can be and still be announced.
    public let lookahead: TimeInterval

    public init(lookahead: TimeInterval = 24 * 60 * 60) {
        self.lookahead = lookahead
    }

    public func alerts(
        tides: TideForecast,
        sunTimes: [SunTimes],
        settings: LowTideAlertSettings,
        alreadyNotified: Set<String>,
        now: Date
    ) -> [LowTideAlert] {
        guard settings.isEnabled else { return [] }
        let beach = settings.beach
        return tides.extremes
            .filter { extreme in
                extreme.kind == .low
                    && extreme.heightMeters <= settings.thresholdMeters
                    && extreme.time > now
                    && extreme.time.timeIntervalSince(now) <= lookahead
                    && Self.isDaylight(extreme.time, sunTimes: sunTimes)
            }
            .map { LowTideAlert(beach: beach, low: $0) }
            .filter { !alreadyNotified.contains($0.id) }
    }

    /// True if `date` falls between sunrise and sunset on a day we have sun times for.
    /// With no sun times the answer is false: an alert for a low in the dark is worse than none.
    static func isDaylight(_ date: Date, sunTimes: [SunTimes]) -> Bool {
        sunTimes.contains { date >= $0.sunrise && date <= $0.sunset }
    }
}
