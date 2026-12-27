import CoastwatchCore
import Foundation
import os

enum TidePoolReminderError: Error, Equatable {
    /// The user doesn't allow notifications.
    case denied
    /// Alerts are switched off remotely.
    case paused
    case limitReached
    /// The reminder's time has already passed.
    case tooLate
    case schedulingFailed
}

/// Keeps the reminders the user set scheduled with iOS, which delivers them without a background refresh.
/// The saved list is the truth: a remote pause cancels what is scheduled, and `sync` restores it afterwards.
actor TidePoolReminders {
    /// iOS keeps at most 64 scheduled notifications per app.
    static let maximumCount = 50
    static let identifierPrefix = "reminder."
    private static let logger = Logger(subsystem: "app.coastwatch", category: "alerts")

    nonisolated let store: TidePoolReminderStore
    private nonisolated let flags: FeatureFlagResolver
    private let notifications: any NotificationPosting
    private let clock: any DateProviding

    init(store: TidePoolReminderStore, flags: FeatureFlagResolver, notifications: any NotificationPosting, clock: any DateProviding) {
        self.store = store
        self.flags = flags
        self.notifications = notifications
        self.clock = clock
    }

    private nonisolated var isAllowed: Bool { !flags.alertsDisabledRemotely && flags.isEnabled(.tidePoolPlanner) }

    /// Lows a reminder covers, so the low-tide alert doesn't announce them again.
    nonisolated var activeIDs: Set<String> { isAllowed ? Set(store.reminders.map(\.id)) : [] }

    func add(_ reminder: TidePoolReminder) async throws(TidePoolReminderError) {
        guard isAllowed else { throw .paused }
        guard reminder.fireDate > clock.now() else { throw .tooLate }
        guard await notifications.requestAuthorization() else { throw .denied }
        removePast()
        guard store.reminders.count < Self.maximumCount else { throw .limitReached }
        do {
            try await schedule(reminder)
        } catch {
            Self.logger.error("Could not schedule \(reminder.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw .schedulingFailed
        }
        if !store.reminders.contains(reminder) { store.reminders.append(reminder) }
    }

    func remove(id: String) async {
        store.reminders.removeAll { $0.id == id }
        await notifications.cancelScheduled([Self.identifierPrefix + id])
    }

    /// Makes what is scheduled match the saved list and the flags.
    func sync() async {
        removePast()
        let scheduled = await notifications.scheduledIdentifiers().filter { $0.hasPrefix(Self.identifierPrefix) }
        let wanted = isAllowed ? store.reminders.filter { $0.fireDate > clock.now() } : []
        let wantedIDs = Set(wanted.map { Self.identifierPrefix + $0.id })
        let unwanted = scheduled.filter { !wantedIDs.contains($0) }
        if !unwanted.isEmpty { await notifications.cancelScheduled(unwanted) }
        for reminder in wanted where !scheduled.contains(Self.identifierPrefix + reminder.id) {
            do {
                try await schedule(reminder)
            } catch {
                Self.logger.error("Could not restore \(reminder.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func removePast() {
        let now = clock.now()
        if store.reminders.contains(where: { $0.low.time <= now }) {
            store.reminders.removeAll { $0.low.time <= now }
        }
    }

    private func schedule(_ reminder: TidePoolReminder) async throws {
        guard let beach = reminder.beach else { return }
        try await notifications.schedule(identifier: Self.identifierPrefix + reminder.id, title: Self.title(for: beach),
                                         body: Self.body(for: reminder), deepLink: .beach(beach.id), at: reminder.fireDate)
    }

    static func title(for beach: Beach) -> String {
        String(localized: "Tide pools tomorrow at \(beach.name)")
    }

    static func body(for reminder: TidePoolReminder) -> String {
        String(localized: "Low tide is \(Format.height(reminder.low.heightMeters)) at \(Format.time(reminder.low.time)). Check waves, weather and alerts before you go.")
    }
}
