import BackgroundTasks
import CoastwatchCore
import Foundation
import os
import UserNotifications

protocol NotificationPosting: Sendable {
    /// Returns whether the user allows notifications.
    func requestAuthorization() async -> Bool
    func post(identifier: String, title: String, body: String) async throws
}

protocol BackgroundScheduling: Sendable {
    func scheduleAppRefresh(identifier: String, earliestBegin: Date) async throws
}

/// Runs from a background app refresh: fetches recent quakes and notifies about new nearby ones.
struct QuakeAlertChecker: Sendable {
    static let taskIdentifier = "dev.harkirat.coastwatch.quake-check"
    static let refreshInterval: TimeInterval = 30 * 60
    private static let logger = Logger(subsystem: "dev.harkirat.coastwatch", category: "alerts")

    let quakes: any QuakeRepository
    let preferences: QuakeAlertPreferences
    let flags: FeatureFlagResolver
    let notifications: any NotificationPosting
    let scheduler: any BackgroundScheduling
    let clock: any DateProviding
    var evaluator = QuakeAlertEvaluator()

    var isActive: Bool {
        flags.isEnabled(.quakeAlerts) && flags.isEnabled(.quakesTab) && preferences.settings.isEnabled
    }

    /// Returns the quakes that were notified.
    @discardableResult
    func check() async -> [Quake] {
        guard isActive else { return [] }
        do {
            let recent = try await quakes.quakes(matching: .sanDiegoRegion, policy: .reloadIgnoringCache).value
            let alerts = evaluator.quakesToAlert(
                recent,
                settings: preferences.settings,
                center: .sanDiego,
                alreadyNotified: preferences.notifiedIDs,
                now: clock.now()
            )
            var posted: [Quake] = []
            for quake in alerts {
                do {
                    try await notifications.post(identifier: quake.id, title: Self.title(for: quake), body: Self.body(for: quake))
                    posted.append(quake)
                } catch {
                    Self.logger.error("Could not post alert for \(quake.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            preferences.markNotified(posted.map(\.id))
            return posted
        } catch {
            Self.logger.error("Quake check failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    func scheduleNextCheck() async {
        guard isActive else { return }
        do {
            try await scheduler.scheduleAppRefresh(
                identifier: Self.taskIdentifier,
                earliestBegin: clock.now().addingTimeInterval(Self.refreshInterval)
            )
        } catch {
            Self.logger.error("Could not schedule quake check: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func title(for quake: Quake) -> String {
        String(localized: "M\(Format.magnitude(quake.magnitude)) earthquake nearby")
    }

    static func body(for quake: Quake) -> String {
        let distance = Format.distance(kilometers: quake.coordinate.distanceKilometers(to: .sanDiego))
        return String(localized: "\(quake.place), \(distance) from San Diego, at \(Format.time(quake.time)).")
    }
}

struct UserNotificationPoster: NotificationPosting {
    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            Logger(subsystem: "dev.harkirat.coastwatch", category: "alerts")
                .error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func post(identifier: String, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["deepLink": DeepLink.quakes.url.absoluteString]
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }
}

struct BGTaskBackgroundScheduler: BackgroundScheduling {
    func scheduleAppRefresh(identifier: String, earliestBegin: Date) async throws {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = earliestBegin
        try await BGTaskScheduler.shared.submitTaskRequest(request)
    }
}

struct NoopNotificationPoster: NotificationPosting {
    func requestAuthorization() async -> Bool { true }
    func post(identifier: String, title: String, body: String) async throws {}
}

struct NoopBackgroundScheduler: BackgroundScheduling {
    func scheduleAppRefresh(identifier: String, earliestBegin: Date) async throws {}
}
