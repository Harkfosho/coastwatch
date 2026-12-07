import CoastwatchCore
import Foundation
import Testing

@Suite("CachedLoader")
struct CachedLoaderTests {
    let clock = MutableClock(pacific("2026-12-06 12:00"))
    let store = InMemoryCacheStore()
    var loader: CachedLoader { CachedLoader(store: store, clock: clock) }

    @Test("First load fetches from the network and saves")
    func firstLoadFetches() async throws {
        let counter = FetchCounter()
        let result = try await loader.load(key: "k", maxAge: 60) { counter.increment(); return 1 }

        #expect(result == Cached(value: 1, fetchedAt: clock.now(), origin: .network))
        #expect(counter.value == 1)
        #expect(await store.summary().entryCount == 1)
    }

    @Test("A fresh entry is served from cache without fetching")
    func freshEntryHitsCache() async throws {
        let counter = FetchCounter()
        _ = try await loader.load(key: "k", maxAge: 60) { counter.increment(); return 1 }
        clock.advance(by: 59)

        let result = try await loader.load(key: "k", maxAge: 60) { counter.increment(); return 2 }

        #expect(result.value == 1)
        #expect(result.origin == .cache)
        #expect(counter.value == 1)
    }

    @Test("An expired entry is refetched")
    func expiredEntryRefetches() async throws {
        _ = try await loader.load(key: "k", maxAge: 60) { 1 }
        clock.advance(by: 60)

        let result = try await loader.load(key: "k", maxAge: 60) { 2 }

        #expect(result.value == 2)
        #expect(result.origin == .network)
        #expect(result.fetchedAt == clock.now())
    }

    @Test("When the network fails, an expired entry is served as stale")
    func networkFailureServesStale() async throws {
        let savedAt = clock.now()
        _ = try await loader.load(key: "k", maxAge: 60) { 1 }
        clock.advance(by: 3_600)

        let result = try await loader.load(key: "k", maxAge: 60) { () throws -> Int in throw URLError(.notConnectedToInternet) }

        #expect(result == Cached(value: 1, fetchedAt: savedAt, origin: .staleCache))
    }

    @Test("When the network fails and nothing is cached, the error propagates")
    func networkFailureWithoutCacheThrows() async {
        await #expect(throws: URLError.self) {
            _ = try await loader.load(key: "k", maxAge: 60) { () throws -> Int in throw URLError(.timedOut) }
        }
    }

    @Test("reloadIgnoringCache always fetches")
    func forceReload() async throws {
        _ = try await loader.load(key: "k", maxAge: 60) { 1 }
        let result = try await loader.load(key: "k", maxAge: 60, policy: .reloadIgnoringCache) { 2 }
        #expect(result.value == 2)
        #expect(result.origin == .network)
    }

    @Test("An entry dated in the future (clock moved back) is treated as expired")
    func futureEntryIsExpired() async throws {
        _ = try await loader.load(key: "k", maxAge: 60) { 1 }
        clock.advance(by: -600)
        let result = try await loader.load(key: "k", maxAge: 60) { 2 }
        #expect(result.value == 2)
    }

    @Test("Keys are independent")
    func keysAreIndependent() async throws {
        _ = try await loader.load(key: "a", maxAge: 60) { 1 }
        let b = try await loader.load(key: "b", maxAge: 60) { 2 }
        #expect(b.value == 2)
        #expect(b.origin == .network)
    }
}

@Suite("DiskCacheStore")
struct DiskCacheStoreTests {
    @Test("Round-trips records, summarises and clears")
    func roundTrip() async throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskCacheStore(directory: directory)
        let older = CacheRecord(data: Data("one".utf8), savedAt: pacific("2026-12-06 08:00"))
        let newer = CacheRecord(data: Data("two".utf8), savedAt: pacific("2026-12-06 09:00"))

        try await store.save(older, for: "tides.9410230.20261206")
        try await store.save(newer, for: "quakes/odd key?")

        #expect(await store.record(for: "tides.9410230.20261206") == older)
        #expect(await store.record(for: "quakes/odd key?") == newer)
        #expect(await store.record(for: "missing") == nil)

        let summary = await store.summary()
        #expect(summary.entryCount == 2)
        #expect(summary.totalBytes > 0)
        #expect(summary.oldestEntry == older.savedAt)

        try await store.removeAll()
        #expect(await store.summary() == .empty)
        #expect(await store.record(for: "tides.9410230.20261206") == nil)
    }

    @Test("A corrupt file is dropped instead of crashing")
    func corruptFileIsDropped() async throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not a plist".utf8).write(to: directory.appending(path: "bad.plist"))

        let store = DiskCacheStore(directory: directory)
        #expect(await store.record(for: "bad") == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "bad.plist").path(percentEncoded: false)))
    }

    @Test("Overwriting a key replaces the record")
    func overwrite() async throws {
        let directory = makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = DiskCacheStore(directory: directory)
        let date = pacific("2026-12-06 08:00")
        try await store.save(CacheRecord(data: Data("a".utf8), savedAt: date), for: "k")
        try await store.save(CacheRecord(data: Data("b".utf8), savedAt: date), for: "k")
        #expect(await store.record(for: "k")?.data == Data("b".utf8))
        #expect(await store.summary().entryCount == 1)
    }
}
