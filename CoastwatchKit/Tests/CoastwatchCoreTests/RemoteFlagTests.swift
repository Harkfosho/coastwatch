import CoastwatchCore
import Foundation
import Testing

@Suite("Remote feature flags")
struct RemoteFlagTests {
    let clock = MutableClock(pacific("2026-12-06 12:00"))

    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "test.remoteflags.\(UUID().uuidString)"))
    }

    private func fetcher(_ http: StubHTTPClient, store: RemoteFlagSnapshotStore) -> RemoteFeatureFlagFetcher {
        RemoteFeatureFlagFetcher(http: http, loader: CachedLoader(store: InMemoryCacheStore(), clock: clock), store: store)
    }

    private func json(_ text: String) -> StubHTTPClient {
        StubHTTPClient { _ in Data(text.utf8) }
    }

    @Test("Remote values win over bundled ones; flags the file leaves out keep the bundled value")
    func layering() async throws {
        let store = RemoteFlagSnapshotStore(defaults: try defaults())
        let source = RemoteFeatureFlagSource(fallback: StaticFeatureFlagSource([.quakesTab: true, .nearestBeach: false]), store: store)
        #expect(source.defaultValues() == [.quakesTab: true, .nearestBeach: false])

        let saved = await fetcher(json(#"{"quakesTab": false, "futureFlag": true}"#), store: store).refresh()
        #expect(saved)
        #expect(source.defaultValues() == [.quakesTab: false, .nearestBeach: false])
        #expect(store.snapshot?.flags["futureFlag"] == true)
        #expect(!source.alertsPaused())
    }

    @Test("Local overrides still beat remote values")
    func overridesWin() async throws {
        let defaults = try defaults()
        let store = RemoteFlagSnapshotStore(defaults: defaults)
        await fetcher(json(#"{"nearestBeach": false}"#), store: store).refresh()
        let resolver = FeatureFlagResolver(source: RemoteFeatureFlagSource(fallback: StaticFeatureFlagSource([:]), store: store), defaults: defaults)
        #expect(!resolver.isEnabled(.nearestBeach))
        resolver.setOverride(true, for: .nearestBeach)
        #expect(resolver.isEnabled(.nearestBeach))
    }

    @Test("The kill switch pauses alerts even when this device overrides the alert flags on")
    func killSwitch() async throws {
        let defaults = try defaults()
        let store = RemoteFlagSnapshotStore(defaults: defaults)
        await fetcher(json(#"{"alertsKillSwitch": true}"#), store: store).refresh()
        let resolver = FeatureFlagResolver(source: RemoteFeatureFlagSource(fallback: StaticFeatureFlagSource([:]), store: store), defaults: defaults)
        resolver.setOverride(true, for: .quakeAlerts)
        resolver.setOverride(true, for: .lowTideAlerts)
        #expect(resolver.alertsDisabledRemotely)
        #expect(store.snapshot?.flags.isEmpty == true)
    }

    @Test("Offline or malformed responses keep the last good snapshot, or the bundled values if there is none")
    func failures() async throws {
        let store = RemoteFlagSnapshotStore(defaults: try defaults())
        let source = RemoteFeatureFlagSource(fallback: StaticFeatureFlagSource([.quakesTab: true]), store: store)
        let offline = StubHTTPClient { _ in throw URLError(.notConnectedToInternet) }
        #expect(await fetcher(offline, store: store).refresh() == false)
        #expect(source.defaultValues() == [.quakesTab: true])

        await fetcher(json(#"{"quakesTab": false}"#), store: store).refresh()
        #expect(await fetcher(json("not json"), store: store).refresh() == false)
        #expect(await fetcher(json(#"{"quakesTab": "no"}"#), store: store).refresh() == false)
        #expect(source.defaultValues() == [.quakesTab: false])
    }

    @Test("The file is downloaded at most once an hour")
    func maxAge() async throws {
        let store = RemoteFlagSnapshotStore(defaults: try defaults())
        let http = json(#"{"quakesTab": true}"#)
        let fetcher = fetcher(http, store: store)
        await fetcher.refresh()
        clock.advance(by: 59 * 60)
        await fetcher.refresh()
        #expect(http.requestCount == 1)
        clock.advance(by: 2 * 60)
        await fetcher.refresh()
        #expect(http.requestCount == 2)
        #expect(http.requestedURLs.last == RemoteFeatureFlagFetcher.defaultURL)
    }

    @Test("The FeatureFlagStore picks up a new snapshot on reload")
    @MainActor
    func storeReload() async throws {
        let defaults = try defaults()
        let snapshots = RemoteFlagSnapshotStore(defaults: defaults)
        let flags = FeatureFlagStore(resolver: FeatureFlagResolver(
            source: RemoteFeatureFlagSource(fallback: StaticFeatureFlagSource([:]), store: snapshots), defaults: defaults))
        #expect(flags.isEnabled(.quakesTab))
        #expect(!flags.alertsPaused)
        await fetcher(json(#"{"quakesTab": false, "alertsKillSwitch": true}"#), store: snapshots).refresh()
        flags.reload()
        #expect(!flags.isEnabled(.quakesTab))
        #expect(flags.alertsPaused)
    }

}
