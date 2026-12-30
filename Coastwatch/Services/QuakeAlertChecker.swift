import BackgroundTasks
import CoastwatchCore
import Foundation
import os
import UserNotifications

protocol NotificationPosting: Sendable {
    /// Returns whether the user allows notifications.
    func requestAuthorization() async -> Bool
    /// `deepLink` opens when the notification is tapped.
    func post(identifier: String, title: String, body: String, deepLink: DeepLink) async throws
    /// Delivered by iOS at `date`, even if the app never runs again before then.
    func schedule(identifier: String, title: String, body: String, deepLink: DeepLink, at date: Date) async throws
    func scheduledIdentifiers() async -> [String]
    func cancelScheduled(_ identifiers: [String]) async
}

protocol BackgroundScheduling: Sendable {
    func scheduleAppRefresh(identifier: String, earliestBegin: Date) async throws
}

/// Runs from a background app refresh: fetches recent quakes and notifies about new nearby ones.
struct QuakeAlertChecker: Sendable {
    private static let logger = Logger(subsystem: "app.coastwatch", category: "alerts")

    let quakes: any QuakeRepository
    let preferences: QuakeAlertPreferences
    let flags: FeatureFlagResolver
    let notifications: any NotificationPosting
    let clock: any DateProviding
    var evaluator = QuakeAlertEvaluator()

    var isActive: Bool {
        !flags.alertsDisabledRemotely
            && flags.isEnabled(.quakeAlerts) && flags.isEnabled(.quakesTab) && preferences.settings.isEnabled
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
                    try await notifications.post(identifier: quake.id, title: Self.title(for: quake),
                                                 body: Self.body(for: quake), deepLink: .quakes)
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
            Logger(subsystem: "app.coastwatch", category: "alerts")
                .error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func post(identifier: String, title: String, body: String, deepLink: DeepLink) async throws {
        try await add(identifier: identifier, title: title, body: body, deepLink: deepLink, trigger: nil)
    }

    func schedule(identifier: String, title: String, body: String, deepLink: DeepLink, at date: Date) async throws {
        // Naming the time zone keeps the reminder on time if the user travels.
        let components = PacificTime.calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: date)
        try await add(identifier: identifier, title: title, body: body, deepLink: deepLink,
                      trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
    }

    func scheduledIdentifiers() async -> [String] {
        await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)
    }

    func cancelScheduled(_ identifiers: [String]) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func add(identifier: String, title: String, body: String, deepLink: DeepLink, trigger: UNNotificationTrigger?) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = [NotificationRouter.deepLinkKey: deepLink.url.absoluteString]
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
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
    func post(identifier: String, title: String, body: String, deepLink: DeepLink) async throws {}
    func schedule(identifier: String, title: String, body: String, deepLink: DeepLink, at date: Date) async throws {}
    func scheduledIdentifiers() async -> [String] { [] }
    func cancelScheduled(_ identifiers: [String]) async {}
}

struct NoopBackgroundScheduler: BackgroundScheduling {
    func scheduleAppRefresh(identifier: String, earliestBegin: Date) async throws {}
}
