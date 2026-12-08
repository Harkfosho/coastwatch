import Foundation
import os

/// The last remote flag file that decoded, kept in shared defaults so the widget, App Intents
/// and background refresh can read it synchronously without touching the network.
public struct RemoteFlagSnapshot: Codable, Equatable, Sendable {
    /// Keyed by raw value, so a newer file's unknown flags survive and are simply ignored.
    public let flags: [String: Bool]
    /// When true, every alert check stops, whatever this device's overrides say.
    public let alertsKillSwitch: Bool

    public init(flags: [String: Bool], alertsKillSwitch: Bool) {
        self.flags = flags
        self.alertsKillSwitch = alertsKillSwitch
    }

    static let killSwitchKey = "alertsKillSwitch"

    /// Decodes a flat JSON object such as `{ "quakesTab": true, "alertsKillSwitch": false }`.
    static func decode(_ data: Data) throws -> RemoteFlagSnapshot {
        var raw = try JSONDecoder().decode([String: Bool].self, from: data)
        let killSwitch = raw.removeValue(forKey: killSwitchKey) ?? false
        return RemoteFlagSnapshot(flags: raw, alertsKillSwitch: killSwitch)
    }

    /// The flags this build knows about.
    public var knownValues: [FeatureFlag: Bool] {
        var values: [FeatureFlag: Bool] = [:]
        for (key, value) in flags {
            if let flag = FeatureFlag(rawValue: key) { values[flag] = value }
        }
        return values
    }
}

public struct RemoteFlagSnapshotStore: Sendable {
    static let key = "remoteFeatureFlags"
    // UserDefaults is documented as thread-safe but not marked Sendable.
    nonisolated(unsafe) private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var snapshot: RemoteFlagSnapshot? {
        get {
            guard let data = defaults.data(forKey: Self.key) else { return nil }
            return try? JSONDecoder().decode(RemoteFlagSnapshot.self, from: data)
        }
        nonmutating set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
        }
    }
}

/// Remote values layered over a fallback source (the bundled JSON): a flag the remote file
/// sets wins, anything it leaves out keeps the fallback value. Local overrides still win over
/// both, in `FeatureFlagResolver`, except for the alerts kill switch.
public struct RemoteFeatureFlagSource: FeatureFlagSource {
    private let fallback: any FeatureFlagSource
    private let store: RemoteFlagSnapshotStore

    public init(fallback: any FeatureFlagSource, store: RemoteFlagSnapshotStore) {
        self.fallback = fallback
        self.store = store
    }

    public func defaultValues() -> [FeatureFlag: Bool] {
        guard let snapshot = store.snapshot else { return fallback.defaultValues() }
        return fallback.defaultValues().merging(snapshot.knownValues) { _, remote in remote }
    }

    public func alertsPaused() -> Bool {
        store.snapshot?.alertsKillSwitch ?? false
    }
}

/// Downloads the remote flag file at most once an hour and saves it for `RemoteFeatureFlagSource`.
public struct RemoteFeatureFlagFetcher: Sendable {
    public static let maxAge: TimeInterval = 60 * 60
    public static let defaultURL = URL(string: "https://raw.githubusercontent.com/Harkfosho/coastwatch/main/Config/flags.json")!
    static let cacheKey = "flags.remote"
    private static let logger = Logger(subsystem: "dev.harkirat.coastwatch", category: "flags")

    private let url: URL
    private let http: any HTTPClient
    private let loader: CachedLoader
    private let store: RemoteFlagSnapshotStore

    public init(url: URL = Self.defaultURL, http: any HTTPClient, loader: CachedLoader, store: RemoteFlagSnapshotStore) {
        self.url = url
        self.http = http
        self.loader = loader
        self.store = store
    }

    /// Returns whether a snapshot was saved. On failure the previous snapshot stays in place,
    /// and with none the fallback (bundled) values apply.
    @discardableResult
    public func refresh(policy: RefreshPolicy = .returnCacheElseLoad) async -> Bool {
        let http = self.http
        let url = self.url
        do {
            let cached = try await loader.load(key: Self.cacheKey, maxAge: Self.maxAge, policy: policy) {
                try RemoteFlagSnapshot.decode(try await http.data(for: .get(url)))
            }
            let unknown = cached.value.flags.keys.filter { FeatureFlag(rawValue: $0) == nil }.sorted()
            if !unknown.isEmpty {
                Self.logger.notice("Ignoring unknown remote flags \(unknown.joined(separator: ","), privacy: .public)")
            }
            store.snapshot = cached.value
            return true
        } catch {
            Self.logger.error("Remote flags unavailable: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
