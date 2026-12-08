import CoastwatchCore
import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    private(set) var cacheSummary: CacheSummary = .empty
    private(set) var alertSettings: QuakeAlertSettings
    private(set) var lowTideSettings: LowTideAlertSettings
    private(set) var notificationsDenied = false

    let flags: FeatureFlagStore
    private let cache: any CacheStore
    private let preferences: QuakeAlertPreferences
    private let lowTidePreferences: LowTideAlertPreferences
    private let notifications: any NotificationPosting
    private let alertRefresh: AlertRefresh

    init(flags: FeatureFlagStore, cache: any CacheStore, preferences: QuakeAlertPreferences,
         lowTidePreferences: LowTideAlertPreferences,
         notifications: any NotificationPosting, alertRefresh: AlertRefresh) {
        self.flags = flags
        self.cache = cache
        self.preferences = preferences
        self.lowTidePreferences = lowTidePreferences
        self.notifications = notifications
        self.alertRefresh = alertRefresh
        self.alertSettings = preferences.settings
        self.lowTideSettings = lowTidePreferences.settings
    }

    var showsAlertSettings: Bool { flags.isEnabled(.quakeAlerts) && flags.isEnabled(.quakesTab) }
    var showsLowTideSettings: Bool { flags.isEnabled(.lowTideAlerts) }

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
            guard await notificationsAllowed() else { return }
        }
        update { $0.isEnabled = enabled }
        if enabled { await alertRefresh.scheduleNextCheck() }
    }

    func setLowTideAlertsEnabled(_ enabled: Bool) async {
        if enabled {
            guard await notificationsAllowed() else { return }
        }
        updateLowTide { $0.isEnabled = enabled }
        if enabled { await alertRefresh.scheduleNextCheck() }
    }

    func setLowTideThreshold(_ meters: Double) {
        updateLowTide { $0.thresholdMeters = meters }
    }

    func setLowTideBeach(_ beachID: String) {
        updateLowTide { $0.beachID = beachID }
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

    private func notificationsAllowed() async -> Bool {
        let granted = await notifications.requestAuthorization()
        notificationsDenied = !granted
        return granted
    }

    private func update(_ change: (inout QuakeAlertSettings) -> Void) {
        change(&alertSettings)
        preferences.settings = alertSettings
    }

    private func updateLowTide(_ change: (inout LowTideAlertSettings) -> Void) {
        change(&lowTideSettings)
        lowTidePreferences.settings = lowTideSettings
    }
}
