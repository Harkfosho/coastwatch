import Foundation
import os

/// Where a value came from, so the UI can say "Offline · updated 2 h ago".
public enum DataOrigin: Equatable, Sendable {
    case network
    case cache
    /// The cache had expired and the network failed, so the last good copy is shown.
    case staleCache
}

public struct Cached<Value: Sendable>: Sendable {
    public let value: Value
    public let fetchedAt: Date
    public let origin: DataOrigin

    public init(value: Value, fetchedAt: Date, origin: DataOrigin) {
        self.value = value
        self.fetchedAt = fetchedAt
        self.origin = origin
    }
}

extension Cached: Equatable where Value: Equatable {}

public enum RefreshPolicy: Sendable {
    /// Use a fresh cache entry if there is one; otherwise fetch.
    case returnCacheElseLoad
    /// Always try the network (pull to refresh, background checks).
    case reloadIgnoringCache
}

/// Offline-first loading with per-key expiry:
/// 1. A cache entry younger than `maxAge` is returned without touching the network.
/// 2. Otherwise the value is fetched and saved.
/// 3. If the fetch fails, an expired entry is returned as `.staleCache` rather than an error.
/// Simultaneous loads of the same key share one fetch.
public struct CachedLoader: Sendable {
    public let store: any CacheStore
    public let clock: any DateProviding
    private let inFlight = InFlightLoads()
    private static let logger = Logger(subsystem: "app.coastwatch", category: "cache")

    public init(store: any CacheStore, clock: any DateProviding) {
        self.store = store
        self.clock = clock
    }

    public func load<Value: Codable & Sendable>(
        key: String,
        maxAge: TimeInterval,
        policy: RefreshPolicy = .returnCacheElseLoad,
        fetch: @escaping @Sendable () async throws -> Value
    ) async throws -> Cached<Value> {
        let now = clock.now()
        let cached = await decodedRecord(Value.self, for: key)

        if policy == .returnCacheElseLoad, let cached, isFresh(cached.savedAt, now: now, maxAge: maxAge) {
            return Cached(value: cached.value, fetchedAt: cached.savedAt, origin: .cache)
        }

        do {
            let value = try await inFlight.value(for: key, fetch: fetch)
            do {
                let data = try JSONEncoder().encode(value)
                try await store.save(CacheRecord(data: data, savedAt: now), for: key)
            } catch {
                // Saving is best effort: the fresh value is still returned.
                Self.logger.error("Could not cache \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            return Cached(value: value, fetchedAt: now, origin: .network)
        } catch {
            if error is CancellationError { throw error }
            guard let cached else { throw error }
            Self.logger.notice("Serving stale \(key, privacy: .public) after fetch failed: \(error.localizedDescription, privacy: .public)")
            return Cached(value: cached.value, fetchedAt: cached.savedAt, origin: .staleCache)
        }
    }

    private func isFresh(_ savedAt: Date, now: Date, maxAge: TimeInterval) -> Bool {
        let age = now.timeIntervalSince(savedAt)
        // A record "from the future" means the device clock moved; treat it as expired.
        return age >= 0 && age < maxAge
    }

    private func decodedRecord<Value: Decodable>(_ type: Value.Type, for key: String) async -> (value: Value, savedAt: Date)? {
        guard let record = await store.record(for: key) else { return nil }
        do {
            return (try JSONDecoder().decode(Value.self, from: record.data), record.savedAt)
        } catch {
            Self.logger.error("Cached \(key, privacy: .public) no longer decodes: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
