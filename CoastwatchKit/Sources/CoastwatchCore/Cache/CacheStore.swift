import Foundation
import os

/// One cached payload and when it was fetched.
public struct CacheRecord: Codable, Equatable, Sendable {
    public let data: Data
    public let savedAt: Date

    public init(data: Data, savedAt: Date) {
        self.data = data
        self.savedAt = savedAt
    }
}

public struct CacheSummary: Equatable, Sendable {
    public let entryCount: Int
    public let totalBytes: Int
    public let oldestEntry: Date?

    public static let empty = CacheSummary(entryCount: 0, totalBytes: 0, oldestEntry: nil)

    public init(entryCount: Int, totalBytes: Int, oldestEntry: Date?) {
        self.entryCount = entryCount
        self.totalBytes = totalBytes
        self.oldestEntry = oldestEntry
    }
}

/// Key-value storage for API payloads. Expiry is decided by `CachedLoader`, not the store,
/// so an expired entry can still be served when the network is down.
public protocol CacheStore: Sendable {
    func record(for key: String) async -> CacheRecord?
    func save(_ record: CacheRecord, for key: String) async throws
    func removeAll() async throws
    func summary() async -> CacheSummary
}

/// Volatile store for tests, previews and UI-test runs.
public actor InMemoryCacheStore: CacheStore {
    private var records: [String: CacheRecord]

    public init(records: [String: CacheRecord] = [:]) {
        self.records = records
    }

    public func record(for key: String) -> CacheRecord? { records[key] }
    public func save(_ record: CacheRecord, for key: String) { records[key] = record }
    public func removeAll() { records.removeAll() }

    public func summary() -> CacheSummary {
        CacheSummary(
            entryCount: records.count,
            totalBytes: records.values.reduce(0) { $0 + $1.data.count },
            oldestEntry: records.values.map(\.savedAt).min()
        )
    }
}

/// Stores one binary property list per key on disk. Lives in the App Group container
/// so the widget and App Intents read the same data the app fetched.
public actor DiskCacheStore: CacheStore {
    private let directory: URL
    private static let logger = Logger(subsystem: "dev.harkirat.coastwatch", category: "cache")

    public init(directory: URL) {
        self.directory = directory
    }

    public func record(for key: String) -> CacheRecord? {
        let url = fileURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try PropertyListDecoder().decode(CacheRecord.self, from: data)
        } catch {
            Self.logger.error("Dropping unreadable cache entry \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    public func save(_ record: CacheRecord, for key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(record).write(to: fileURL(for: key), options: .atomic)
    }

    public func removeAll() throws {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
        for url in try entryURLs() {
            try FileManager.default.removeItem(at: url)
        }
    }

    public func summary() -> CacheSummary {
        guard let urls = try? entryURLs() else { return .empty }
        var bytes = 0
        var oldest: Date?
        for url in urls {
            bytes += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if let data = try? Data(contentsOf: url),
               let record = try? PropertyListDecoder().decode(CacheRecord.self, from: data) {
                oldest = min(oldest ?? record.savedAt, record.savedAt)
            }
        }
        return CacheSummary(entryCount: urls.count, totalBytes: bytes, oldestEntry: oldest)
    }

    private func entryURLs() throws -> [URL] {
        try FileManager.default
            .contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
            .filter { $0.pathExtension == "plist" }
    }

    /// Percent-encodes the key so distinct keys never collide on disk.
    private func fileURL(for key: String) -> URL {
        let safe = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
        return directory.appending(path: safe + ".plist")
    }
}
