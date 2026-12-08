import CoastwatchCore
import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    private(set) var cacheSummary: CacheSummary = .empty
    private(set) var alertSettings: QuakeAlertSettings
    private(set) var notificationsDenied = false

    let flags: FeatureFlagStore
    private let cache: any CacheStore
    private let preferences: QuakeAlertPreferences
    private let notifications: any NotificationPosting
    private let alertChecker: QuakeAlertChecker

    init(flags: FeatureFlagStore, cache: any CacheStore, preferences: QuakeAlertPreferences,
         notifications: any NotificationPosting, alertChecker: QuakeAlertChecker) {
        self.flags = flags
        self.cache = cache
        self.preferences = preferences
        self.notifications = notifications
        self.alertChecker = alertChecker
        self.alertSettings = preferences.settings
    }

    var showsAlertSettings: Bool { flags.isEnabled(.quakeAlerts) && flags.isEnabled(.quakesTab) }

    func refreshCacheSummary() async {
        cacheSummary = await cache.summary()
    }

    func clearCache() async {
        do {
            try await cache.removeAll()
        } catch {
            AppLog.storage.error("Clearing cache failed: \(error.localizedDescription, privacy: .public)")
        }
        await refreshCacheSummary()
    }

    func setAlertsEnabled(_ enabled: Bool) async {
        if enabled {
            let granted = await notifications.requestAuthorization()
            notificationsDenied = !granted
            guard granted else { return }
        }
        update { $0.isEnabled = enabled }
        if enabled { await alertChecker.scheduleNextCheck() }
    }

    func setMinimumMagnitude(_ magnitude: Double) {
        update { $0.minimumMagnitude = magnitude }
    }

    func setRadius(_ kilometers: Double) {
        update { $0.radiusKilometers = kilometers }
    }

    func setFlag(_ flag: FeatureFlag, enabled: Bool) {
        flags.setOverride(enabled == flags.resolver.defaultValue(for: flag) ? nil : enabled, for: flag)
    }

    private func update(_ change: (inout QuakeAlertSettings) -> Void) {
        change(&alertSettings)
        preferences.settings = alertSettings
    }
}
