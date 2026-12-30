import CoastwatchCore
import Foundation
import os

/// Runs from a background app refresh: notifies about very low tides coming up in daylight
/// at the beach chosen in Settings.
struct LowTideAlertChecker: Sendable {
    private static let logger = Logger(subsystem: "app.coastwatch", category: "alerts")

    let tides: any TideRepository
    let weather: any WeatherRepository
    let preferences: LowTideAlertPreferences
    let flags: FeatureFlagResolver
    let notifications: any NotificationPosting
    let clock: any DateProviding
    let reminders: TidePoolReminders
    var evaluator = LowTideAlertEvaluator()

    var isActive: Bool {
        !flags.alertsDisabledRemotely && flags.isEnabled(.lowTideAlerts) && preferences.settings.isEnabled
    }

    /// Returns the lows that were notified.
    @discardableResult
    func check() async -> [LowTideAlert] {
        guard isActive else { return [] }
        let settings = preferences.settings
        let beach = settings.beach
        let now = clock.now()
        do {
            // Tide predictions change rarely and the cache keeps them for a day, so cached data is fine.
            async let tideForecast = tides.tides(for: beach.tideStation, startingOn: now, policy: .returnCacheElseLoad)
            async let weatherForecast = weather.weather(at: beach.coordinate, day: now, policy: .returnCacheElseLoad)
            let (tideResult, weatherResult) = try await (tideForecast, weatherForecast)
            let alerts = evaluator.alerts(
                tides: tideResult.value,
                sunTimes: weatherResult.value.sunTimes,
                settings: settings,
                alreadyNotified: preferences.notifiedIDs.union(reminders.activeIDs),
                now: now
            )
            var posted: [LowTideAlert] = []
            for alert in alerts {
                do {
                    try await notifications.post(identifier: alert.id, title: Self.title(for: alert),
                                                 body: Self.body(for: alert), deepLink: .beach(alert.beach.id))
                    posted.append(alert)
                } catch {
                    Self.logger.error("Could not post low-tide alert \(alert.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            preferences.markNotified(posted.map(\.id))
            return posted
        } catch {
            Self.logger.error("Low-tide check failed for \(beach.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    static func title(for alert: LowTideAlert) -> String {
        String(localized: "Low tide at \(alert.beach.name)")
    }

    static func body(for alert: LowTideAlert) -> String {
        String(localized: "\(Format.height(alert.low.heightMeters)) at \(Format.time(alert.low.time)), in daylight.")
    }
}
