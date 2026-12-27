import Foundation
import Observation
import os

/// The App Group shared by the app, the widget and App Intents.
public enum AppGroup {
    public static let identifier = "group.app.coastwatch"
    private static let logger = Logger(subsystem: "app.coastwatch", category: "storage")

    public static var userDefaults: UserDefaults {
        guard let defaults = UserDefaults(suiteName: identifier) else {
            logger.error("App Group defaults unavailable; widget will not see app settings")
            return .standard
        }
        return defaults
    }

    public static var cacheDirectory: URL {
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            return container.appending(path: "Library/Caches/Coastwatch", directoryHint: .isDirectory)
        }
        logger.error("App Group container unavailable; caching privately")
        return URL.cachesDirectory.appending(path: "Coastwatch", directoryHint: .isDirectory)
    }
}

/// Favourite beaches, stored in shared defaults so the widget can default to one.
@MainActor
@Observable
public final class FavoritesStore {
    public nonisolated static let key = "favoriteBeachIDs"

    public private(set) var ids: Set<String>
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.ids = Self.storedIDs(in: defaults)
    }

    public func contains(_ beach: Beach) -> Bool { ids.contains(beach.id) }

    public func toggle(_ beach: Beach) {
        if ids.contains(beach.id) { ids.remove(beach.id) } else { ids.insert(beach.id) }
        defaults.set(ids.sorted(), forKey: Self.key)
    }

    public nonisolated static func storedIDs(in defaults: UserDefaults) -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    /// The first favourite in catalog order, else the default beach.
    public nonisolated static func preferredBeach(in defaults: UserDefaults) -> Beach {
        let ids = storedIDs(in: defaults)
        return BeachCatalog.all.first { ids.contains($0.id) } ?? BeachCatalog.defaultBeach
    }
}

/// The activity to score beaches for, in shared defaults so the widget and Siri use it too.
@MainActor
@Observable
public final class ActivityStore {
    public nonisolated static let key = "selectedActivity"

    public private(set) var activity: BeachActivity
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.activity = Self.stored(in: defaults)
    }

    public func select(_ activity: BeachActivity) {
        self.activity = activity
        defaults.set(activity.rawValue, forKey: Self.key)
    }

    public nonisolated static func stored(in defaults: UserDefaults) -> BeachActivity {
        defaults.string(forKey: key).flatMap(BeachActivity.init) ?? .walk
    }
}

/// Quake alert preferences and the IDs already notified, so a quake never alerts twice.
public struct QuakeAlertPreferences: Sendable {
    private static let settingsKey = "quakeAlertSettings"
    private static let notifiedKey = "quakeAlertNotifiedIDs"
    private static let maxRememberedIDs = 200

    // UserDefaults is documented as thread-safe but not marked Sendable.
    nonisolated(unsafe) private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var settings: QuakeAlertSettings {
        get {
            guard let data = defaults.data(forKey: Self.settingsKey),
                  let settings = try? JSONDecoder().decode(QuakeAlertSettings.self, from: data) else {
                return QuakeAlertSettings()
            }
            return settings
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.settingsKey)
        }
    }

    public var notifiedIDs: Set<String> {
        Set(defaults.stringArray(forKey: Self.notifiedKey) ?? [])
    }

    public func markNotified(_ ids: [String]) {
        let existing = defaults.stringArray(forKey: Self.notifiedKey) ?? []
        let merged = (existing + ids.filter { !existing.contains($0) }).suffix(Self.maxRememberedIDs)
        defaults.set(Array(merged), forKey: Self.notifiedKey)
    }
}

/// Low-tide alert preferences and the lows already notified.
public struct LowTideAlertPreferences: Sendable {
    private static let settingsKey = "lowTideAlertSettings"
    private static let notifiedKey = "lowTideAlertNotifiedIDs"
    private static let maxRememberedIDs = 100

    // UserDefaults is documented as thread-safe but not marked Sendable.
    nonisolated(unsafe) private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var settings: LowTideAlertSettings {
        get {
            guard let data = defaults.data(forKey: Self.settingsKey),
                  let settings = try? JSONDecoder().decode(LowTideAlertSettings.self, from: data) else {
                return LowTideAlertSettings()
            }
            return settings
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.settingsKey)
        }
    }

    public var notifiedIDs: Set<String> {
        Set(defaults.stringArray(forKey: Self.notifiedKey) ?? [])
    }

    public func markNotified(_ ids: [String]) {
        let existing = defaults.stringArray(forKey: Self.notifiedKey) ?? []
        let merged = (existing + ids.filter { !existing.contains($0) }).suffix(Self.maxRememberedIDs)
        defaults.set(Array(merged), forKey: Self.notifiedKey)
    }
}

/// The tide pool reminders the user has set, soonest first.
public struct TidePoolReminderStore: Sendable {
    private static let key = "tidePoolReminders"
    private static let logger = Logger(subsystem: "app.coastwatch", category: "storage")

    // UserDefaults is documented as thread-safe but not marked Sendable.
    nonisolated(unsafe) private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var reminders: [TidePoolReminder] {
        get {
            guard let data = defaults.data(forKey: Self.key) else { return [] }
            do {
                return try JSONDecoder().decode([TidePoolReminder].self, from: data)
            } catch {
                Self.logger.error("Saved tide pool reminders are unreadable: \(error.localizedDescription, privacy: .public)")
                return []
            }
        }
        nonmutating set {
            do {
                defaults.set(try JSONEncoder().encode(newValue.sorted { $0.low.time < $1.low.time }), forKey: Self.key)
            } catch {
                Self.logger.error("Could not save tide pool reminders: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
