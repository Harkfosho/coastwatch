import Foundation
import Observation
import os

public enum FeatureFlag: String, CaseIterable, Codable, Sendable {
    /// The 0–100 beach-window score and best-time highlight.
    case beachWindowScore
    /// The whole Quakes tab and the quake Siri shortcut.
    case quakesTab
    /// Background checks that notify about nearby earthquakes.
    case quakeAlerts
    /// "Nearest beach" sorting using the device location.
    case nearestBeach
    /// Background checks that notify about very low tides during daylight.
    case lowTideAlerts
    /// The "Count down to low tide" Live Activity on the beach screen.
    case lowTideLiveActivity
    /// Weather Service alerts and rip current risk, shown on the beach screen and limiting the score.
    case safetyAlerts
    /// Choosing an activity to score for. Off means everyone gets the walking score.
    case activityModes
    /// The "Best today" ranking on the Beaches screen, which loads every beach.
    case bestBeachToday
    /// The "Next 7 days" card on the beach screen.
    case weekOutlook
    /// The tide pool planner and its reminders.
    case tidePoolPlanner
    /// Sharing a beach, a time and its forecast as a card.
    case planSharing

    /// Used when the flag source does not mention the flag.
    public var fallbackValue: Bool { true }

    /// The UserDefaults key for a local override. Also settable as a launch argument,
    /// for example `-flag.quakesTab NO`.
    public var overrideKey: String { "flag.\(rawValue)" }
}

/// Where default flag values come from. A remote-config service would be another conformer.
public protocol FeatureFlagSource: Sendable {
    func defaultValues() -> [FeatureFlag: Bool]
    /// A remote switch that stops every alert check, ahead of any local override.
    func alertsPaused() -> Bool
}

extension FeatureFlagSource {
    public func alertsPaused() -> Bool { false }
}

/// Reads defaults from a JSON object such as `{ "quakesTab": true }` bundled with the app.
public struct BundledFeatureFlagSource: FeatureFlagSource {
    private let values: [FeatureFlag: Bool]
    private static let logger = Logger(subsystem: "app.coastwatch", category: "flags")

    public init(url: URL?) {
        guard let url else {
            Self.logger.error("Feature flag file missing; using fallback values")
            self.values = [:]
            return
        }
        do {
            let raw = try JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: url))
            var values: [FeatureFlag: Bool] = [:]
            for (key, value) in raw {
                guard let flag = FeatureFlag(rawValue: key) else {
                    Self.logger.notice("Ignoring unknown feature flag \(key, privacy: .public)")
                    continue
                }
                values[flag] = value
            }
            self.values = values
        } catch {
            Self.logger.error("Feature flag file unreadable: \(error.localizedDescription, privacy: .public)")
            self.values = [:]
        }
    }

    public func defaultValues() -> [FeatureFlag: Bool] { values }
}

public struct StaticFeatureFlagSource: FeatureFlagSource {
    private let values: [FeatureFlag: Bool]
    public init(_ values: [FeatureFlag: Bool]) { self.values = values }
    public func defaultValues() -> [FeatureFlag: Bool] { values }
}

/// Resolves a flag: local override (UserDefaults or launch argument) wins over the source default.
/// A plain value type so the widget and background tasks can read flags off the main actor.
public struct FeatureFlagResolver: Sendable {
    private let source: any FeatureFlagSource
    // UserDefaults is documented as thread-safe but not marked Sendable.
    nonisolated(unsafe) private let defaults: UserDefaults

    public init(source: any FeatureFlagSource, defaults: UserDefaults) {
        self.source = source
        self.defaults = defaults
    }

    public func isEnabled(_ flag: FeatureFlag) -> Bool {
        override(for: flag) ?? defaultValue(for: flag)
    }

    /// True when the remote kill switch is on. Alert checks test this before anything else.
    public var alertsDisabledRemotely: Bool {
        source.alertsPaused()
    }

    public func defaultValue(for flag: FeatureFlag) -> Bool {
        source.defaultValues()[flag] ?? flag.fallbackValue
    }

    public func override(for flag: FeatureFlag) -> Bool? {
        switch defaults.object(forKey: flag.overrideKey) {
        case let value as Bool:
            return value
        case let text as String: // launch arguments arrive as strings
            switch text.lowercased() {
            case "yes", "true", "1": return true
            case "no", "false", "0": return false
            default: return nil
            }
        default:
            return nil
        }
    }

    public func setOverride(_ value: Bool?, for flag: FeatureFlag) {
        if let value {
            defaults.set(value, forKey: flag.overrideKey)
        } else {
            defaults.removeObject(forKey: flag.overrideKey)
        }
    }
}

/// Observable flag state for SwiftUI. Changing an override updates every screen immediately.
@MainActor
@Observable
public final class FeatureFlagStore {
    public private(set) var values: [FeatureFlag: Bool]
    public private(set) var alertsPaused: Bool
    @ObservationIgnored public let resolver: FeatureFlagResolver

    public init(resolver: FeatureFlagResolver) {
        self.resolver = resolver
        self.values = Dictionary(uniqueKeysWithValues: FeatureFlag.allCases.map { ($0, resolver.isEnabled($0)) })
        self.alertsPaused = resolver.alertsDisabledRemotely
    }

    /// Re-reads every flag, after the remote file changes.
    public func reload() {
        values = Dictionary(uniqueKeysWithValues: FeatureFlag.allCases.map { ($0, resolver.isEnabled($0)) })
        alertsPaused = resolver.alertsDisabledRemotely
    }

    public func isEnabled(_ flag: FeatureFlag) -> Bool {
        values[flag] ?? flag.fallbackValue
    }

    public func isOverridden(_ flag: FeatureFlag) -> Bool {
        resolver.override(for: flag) != nil
    }

    public func setOverride(_ value: Bool?, for flag: FeatureFlag) {
        resolver.setOverride(value, for: flag)
        values[flag] = resolver.isEnabled(flag)
    }

    public func resetAll() {
        for flag in FeatureFlag.allCases { setOverride(nil, for: flag) }
    }
}
