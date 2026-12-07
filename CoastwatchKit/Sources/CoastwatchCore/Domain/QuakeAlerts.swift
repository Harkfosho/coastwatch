import Foundation

public struct QuakeAlertSettings: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var minimumMagnitude: Double
    public var radiusKilometers: Double

    public init(isEnabled: Bool = false, minimumMagnitude: Double = 4.0, radiusKilometers: Double = 100) {
        self.isEnabled = isEnabled
        self.minimumMagnitude = minimumMagnitude
        self.radiusKilometers = radiusKilometers
    }

    public static let magnitudeOptions: [Double] = [3.0, 4.0, 5.0]
    public static let radiusOptions: [Double] = [50, 100, 200]
}

/// Decides which earthquakes deserve a notification. Pure, so the rules are unit tested
/// without notifications or background tasks.
public struct QuakeAlertEvaluator: Sendable {
    /// Quakes older than this are not news by the time a background refresh runs.
    public let maxAge: TimeInterval
    /// Never post more than this many alerts from one check.
    public let maxAlertsPerCheck: Int

    public init(maxAge: TimeInterval = 6 * 60 * 60, maxAlertsPerCheck: Int = 3) {
        self.maxAge = maxAge
        self.maxAlertsPerCheck = maxAlertsPerCheck
    }

    public func quakesToAlert(
        _ quakes: [Quake],
        settings: QuakeAlertSettings,
        center: Coordinate,
        alreadyNotified: Set<String>,
        now: Date
    ) -> [Quake] {
        guard settings.isEnabled else { return [] }
        return quakes
            .filter { quake in
                quake.magnitude >= settings.minimumMagnitude
                    && quake.coordinate.distanceKilometers(to: center) <= settings.radiusKilometers
                    && now.timeIntervalSince(quake.time) <= maxAge
                    && !alreadyNotified.contains(quake.id)
            }
            .sorted { $0.magnitude > $1.magnitude }
            .prefix(maxAlertsPerCheck)
            .map { $0 }
    }
}
