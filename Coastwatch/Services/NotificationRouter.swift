import Foundation
import os
import UIKit
import UserNotifications

/// Opens a tapped notification's deep link, and shows banners while the app is open.
/// The link goes through `UIApplication.open`, so it lands in `RootView.onOpenURL` like any other.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let deepLinkKey = "deepLink"
    static let shared = NotificationRouter()
    private static let logger = Logger(subsystem: "dev.harkirat.coastwatch", category: "navigation")

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let userInfo = response.notification.request.content.userInfo
        guard let text = userInfo[Self.deepLinkKey] as? String,
              let url = URL(string: text), DeepLink(url: url) != nil else {
            Self.logger.notice("Notification \(response.notification.request.identifier, privacy: .public) has no deep link")
            return
        }
        await Self.open(url)
    }

    @MainActor
    private static func open(_ url: URL) {
        UIApplication.shared.open(url)
    }
}
