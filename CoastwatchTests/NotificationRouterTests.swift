@testable import Coastwatch
import Foundation
import Testing
import UserNotifications

/// Decodes empty values, the only way to make a `UNNotificationResponse` outside iOS itself.
private final class EmptyDecoder: NSKeyedUnarchiver {
    override func decodeObject(forKey key: String) -> Any? { nil }
    override func decodeInt64(forKey key: String) -> Int64 { 0 }
    override func decodeBool(forKey key: String) -> Bool { false }
}

@MainActor
@Suite("NotificationRouter")
struct NotificationRouterTests {
    private func decoder() throws -> EmptyDecoder {
        try EmptyDecoder(forReadingFrom: NSKeyedArchiver.archivedData(withRootObject: NSString(), requiringSecureCoding: true))
    }

    private func response() throws -> UNNotificationResponse {
        let request = UNNotificationRequest(identifier: "test", content: UNMutableNotificationContent(), trigger: nil)
        let notification = try #require(UNNotification(coder: decoder()))
        notification.setValue(request, forKey: "request")
        let response = try #require(UNNotificationResponse(coder: decoder()))
        response.setValue(notification, forKey: "notification")
        return response
    }

    /// iOS updates the app's snapshot in this callback and crashes the app off the main thread.
    @Test("Finishes a tapped notification on the main thread")
    func finishesOnMainThread() async throws {
        let response = try response()
        let delegate: any UNUserNotificationCenterDelegate = NotificationRouter.shared
        let onMainThread = await withCheckedContinuation { continuation in
            delegate.userNotificationCenter?(.current(), didReceive: response, withCompletionHandler: {
                continuation.resume(returning: Thread.isMainThread)
            })
        }
        #expect(onMainThread)
    }
}
