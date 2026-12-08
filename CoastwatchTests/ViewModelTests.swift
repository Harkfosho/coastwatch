@testable import Coastwatch
import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@MainActor
@Suite("BeachListViewModel")
struct BeachListViewModelTests {
    private func makeViewModel(
        flags: FeatureFlagStore = makeFlags(),
        location: any LocationProviding = FixedLocationProvider(coordinate: Coordinate(latitude: 32.58, longitude: -117.12))
    ) -> BeachListViewModel {
        BeachListViewModel(favorites: FavoritesStore(defaults: freshDefaults()), flags: flags, location: location)
    }

    @Test("Search matches name or neighbourhood, ignoring case")
    func search() {
        let viewModel = makeViewModel()
        viewModel.searchText = "la jolla"
        #expect(viewModel.visibleBeaches.map(\.id) == ["la-jolla-shores", "windansea"])
        viewModel.searchText = "nowhere"
        #expect(viewModel.visibleBeaches.isEmpty)
    }

    @Test("Favourites are listed separately")
    func favorites() throws {
        let viewModel = makeViewModel()
        let coronado = try #require(BeachCatalog.beach(id: "coronado"))
        viewModel.toggleFavorite(coronado)
        #expect(viewModel.favoriteBeaches == [coronado])
        #expect(!viewModel.otherBeaches.contains(coronado))
    }

    @Test("Sorting by distance puts the nearest beach first, and toggles back off")
    func nearest() async {
        let viewModel = makeViewModel()
        await viewModel.toggleNearest()
        #expect(viewModel.isSortedByDistance)
        #expect(viewModel.visibleBeaches.first?.id == "imperial-beach")
        #expect(viewModel.distanceKilometers(to: BeachCatalog.all[0]) != nil)

        await viewModel.toggleNearest()
        #expect(viewModel.locationStatus == .idle)
        #expect(viewModel.visibleBeaches.first?.id == "torrey-pines")
    }

    @Test("Denied permission is reported, not swallowed")
    func denied() async {
        let viewModel = makeViewModel(location: DeniedLocationProvider())
        await viewModel.toggleNearest()
        #expect(viewModel.locationStatus == .denied)
        #expect(!viewModel.isSortedByDistance)
    }

    @Test("The nearestBeach flag disables distance sorting")
    func flagOff() async {
        let viewModel = makeViewModel(flags: makeFlags([.nearestBeach: false]))
        #expect(!viewModel.isNearestAvailable)
        await viewModel.toggleNearest()
        #expect(!viewModel.isSortedByDistance)
        #expect(viewModel.distanceKilometers(to: BeachCatalog.all[0]) == nil)
    }
}

@MainActor
@Suite("BeachDetailViewModel")
struct BeachDetailViewModelTests {
    let clock = FixedDateProvider(Fixtures.referenceDate)

    private func makeViewModel(http: any HTTPClient, flags: FeatureFlagStore = makeFlags()) -> BeachDetailViewModel {
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: clock)
        return BeachDetailViewModel(beach: BeachCatalog.defaultBeach, service: services.forecast, flags: flags, clock: clock)
    }

    @Test("Loads tides, conditions and a score from all three sources")
    func loads() async throws {
        let viewModel = makeViewModel(http: FixtureHTTPClient())
        await viewModel.loadIfNeeded()

        #expect(viewModel.report != nil)
        #expect(viewModel.todaysTidePoints.count == 24)
        #expect(viewModel.todaysExtremes.count == 4)
        let next = try #require(viewModel.nextExtreme)
        #expect(next.time > clock.now())
        #expect(viewModel.currentConditions?.waveHeightMeters != nil)
        #expect(viewModel.currentScore != nil)
        #expect(viewModel.daylightScores.count >= 9)
        #expect(viewModel.freshness != nil)
        #expect(!viewModel.conditionsUnavailable)
    }

    @Test("Loading twice does not refetch; refresh bypasses the cache")
    func caching() async {
        let http = CountingFixtureClient()
        let viewModel = makeViewModel(http: http)
        await viewModel.loadIfNeeded()
        let afterFirst = http.requestCount
        await viewModel.loadIfNeeded()
        #expect(http.requestCount == afterFirst)
        await viewModel.refresh()
        #expect(http.requestCount == afterFirst * 2)
    }

    @Test("With the score flag off, no score or window is shown")
    func scoreFlagOff() async {
        let viewModel = makeViewModel(http: FixtureHTTPClient(), flags: makeFlags([.beachWindowScore: false]))
        await viewModel.loadIfNeeded()
        #expect(!viewModel.showsScore)
        #expect(viewModel.currentScore == nil)
        #expect(viewModel.bestWindow == nil)
        #expect(!viewModel.todaysTidePoints.isEmpty)
    }

    @Test("Offline with nothing cached shows an offline error")
    func offline() async {
        let viewModel = makeViewModel(http: OfflineHTTPClient())
        await viewModel.loadIfNeeded()
        guard case .failed(let failure) = viewModel.state else {
            Issue.record("Expected failure, got \(viewModel.state)")
            return
        }
        #expect(failure.kind == .offline)
    }

    @Test("Scrubbing the chart interpolates the tide height")
    func scrubbing() async {
        let viewModel = makeViewModel(http: FixtureHTTPClient())
        await viewModel.loadIfNeeded()
        viewModel.selectedTime = pacific("2026-12-06 10:30")
        let height = viewModel.selectedHeight
        let before = viewModel.tideForecast?.height(at: pacific("2026-12-06 10:00"))
        let after = viewModel.tideForecast?.height(at: pacific("2026-12-06 11:00"))
        #expect(height != nil)
        if let height, let before, let after {
            #expect(height == (before + after) / 2)
        }
    }
}

@MainActor
@Suite("QuakesViewModel")
struct QuakesViewModelTests {
    let clock = FixedDateProvider(Fixtures.referenceDate)

    @Test("Filters by magnitude and time window, newest first")
    func filters() async {
        let repository = StubQuakeRepository([
            quake("recent-small", magnitude: 2.1, hoursAgo: 1),
            quake("recent-big", magnitude: 4.2, hoursAgo: 2),
            quake("old-mid", magnitude: 3.1, hoursAgo: 48),
        ])
        let viewModel = QuakesViewModel(repository: repository, clock: clock)
        await viewModel.loadIfNeeded()

        #expect(viewModel.visibleQuakes.map(\.id) == ["recent-small", "recent-big", "old-mid"])
        viewModel.magnitudeFilter = .three
        #expect(viewModel.visibleQuakes.map(\.id) == ["recent-big", "old-mid"])
        viewModel.timeWindow = .day
        #expect(viewModel.visibleQuakes.map(\.id) == ["recent-big"])
        #expect(viewModel.largestQuake?.id == "recent-big")
    }

    @Test("A failed refresh keeps the quakes already shown")
    func refreshFailureKeepsData() async {
        let repository = StubQuakeRepository([quake("a", magnitude: 3, hoursAgo: 1)])
        let viewModel = QuakesViewModel(repository: repository, clock: clock)
        await viewModel.loadIfNeeded()
        repository.fail(with: .notConnectedToInternet)
        await viewModel.refresh()
        #expect(viewModel.visibleQuakes.map(\.id) == ["a"])
        #expect(repository.policies == [.returnCacheElseLoad, .reloadIgnoringCache])
    }

    @Test("A failed first load shows the error")
    func firstLoadFailure() async {
        let repository = StubQuakeRepository([])
        repository.fail(with: .timedOut)
        let viewModel = QuakesViewModel(repository: repository, clock: clock)
        await viewModel.loadIfNeeded()
        guard case .failed(let failure) = viewModel.state else {
            Issue.record("Expected failure")
            return
        }
        #expect(failure.kind == .offline)
    }

    @Test("Distances are measured from San Diego")
    func distance() {
        let viewModel = QuakesViewModel(repository: StubQuakeRepository([]), clock: clock)
        #expect(abs(viewModel.distanceKilometers(quake("x", magnitude: 3, hoursAgo: 1, kilometersNorth: 50)) - 50) < 0.5)
    }
}

@MainActor
@Suite("SettingsViewModel")
struct SettingsViewModelTests {
    private func makeViewModel(granted: Bool, flags: FeatureFlagStore = makeFlags(), cache: any CacheStore = InMemoryCacheStore())
        -> (SettingsViewModel, RecordingScheduler, QuakeAlertPreferences) {
        let defaults = freshDefaults()
        let preferences = QuakeAlertPreferences(defaults: defaults)
        let scheduler = RecordingScheduler()
        let notifications = RecordingNotifications(granted: granted)
        let checker = QuakeAlertChecker(
            quakes: StubQuakeRepository([]), preferences: preferences, flags: flags.resolver,
            notifications: notifications, scheduler: scheduler, clock: FixedDateProvider(Fixtures.referenceDate)
        )
        let viewModel = SettingsViewModel(flags: flags, cache: cache, preferences: preferences,
                                          notifications: notifications, alertChecker: checker)
        return (viewModel, scheduler, preferences)
    }

    @Test("Turning on alerts asks permission, saves, and schedules a check")
    func enableAlerts() async {
        let (viewModel, scheduler, preferences) = makeViewModel(granted: true)
        await viewModel.setAlertsEnabled(true)
        #expect(viewModel.alertSettings.isEnabled)
        #expect(preferences.settings.isEnabled)
        #expect(scheduler.scheduled.count == 1)
        viewModel.setMinimumMagnitude(3)
        viewModel.setRadius(200)
        #expect(preferences.settings == QuakeAlertSettings(isEnabled: true, minimumMagnitude: 3, radiusKilometers: 200))
    }

    @Test("If notifications are denied, alerts stay off and the user is told")
    func deniedNotifications() async {
        let (viewModel, scheduler, preferences) = makeViewModel(granted: false)
        await viewModel.setAlertsEnabled(true)
        #expect(!viewModel.alertSettings.isEnabled)
        #expect(!preferences.settings.isEnabled)
        #expect(viewModel.notificationsDenied)
        #expect(scheduler.scheduled.isEmpty)
    }

    @Test("Setting a flag back to its default removes the override")
    func flagOverride() {
        let flags = makeFlags([.quakesTab: true])
        let (viewModel, _, _) = makeViewModel(granted: true, flags: flags)
        viewModel.setFlag(.quakesTab, enabled: false)
        #expect(flags.isOverridden(.quakesTab))
        #expect(!viewModel.showsAlertSettings)
        viewModel.setFlag(.quakesTab, enabled: true)
        #expect(!flags.isOverridden(.quakesTab))
        #expect(viewModel.showsAlertSettings)
    }

    @Test("Clearing the cache empties it and refreshes the summary")
    func clearCache() async throws {
        let cache = InMemoryCacheStore()
        await cache.save(CacheRecord(data: Data([1, 2, 3]), savedAt: Fixtures.referenceDate), for: "k")
        let (viewModel, _, _) = makeViewModel(granted: true, cache: cache)
        await viewModel.refreshCacheSummary()
        #expect(viewModel.cacheSummary.entryCount == 1)
        await viewModel.clearCache()
        #expect(viewModel.cacheSummary == .empty)
    }
}

@Suite("QuakeAlertChecker")
struct QuakeAlertCheckerTests {
    private func makeChecker(
        quakes: [Quake], enabled: Bool = true, flags: [FeatureFlag: Bool] = [:]
    ) -> (QuakeAlertChecker, RecordingNotifications, RecordingScheduler) {
        let defaults = freshDefaults()
        let preferences = QuakeAlertPreferences(defaults: defaults)
        preferences.settings = QuakeAlertSettings(isEnabled: enabled, minimumMagnitude: 4, radiusKilometers: 100)
        let notifications = RecordingNotifications()
        let scheduler = RecordingScheduler()
        let checker = QuakeAlertChecker(
            quakes: StubQuakeRepository(quakes), preferences: preferences,
            flags: FeatureFlagResolver(source: StaticFeatureFlagSource(flags), defaults: defaults),
            notifications: notifications, scheduler: scheduler, clock: FixedDateProvider(Fixtures.referenceDate)
        )
        return (checker, notifications, scheduler)
    }

    @Test("Posts each qualifying quake once")
    func postsOnce() async {
        let (checker, notifications, _) = makeChecker(quakes: [
            quake("near-strong", magnitude: 4.5, hoursAgo: 1),
            quake("near-weak", magnitude: 3.0, hoursAgo: 1),
            quake("far-strong", magnitude: 5.0, hoursAgo: 1, kilometersNorth: 250),
        ])
        let first = await checker.check()
        #expect(first.map(\.id) == ["near-strong"])
        #expect(notifications.postedIDs == ["near-strong"])

        let second = await checker.check()
        #expect(second.isEmpty)
        #expect(notifications.postedIDs == ["near-strong"])
    }

    @Test("Does nothing when alerts or the flags are off")
    func inactive() async {
        let quakes = [quake("near-strong", magnitude: 4.5, hoursAgo: 1)]
        let (disabled, disabledNotes, disabledScheduler) = makeChecker(quakes: quakes, enabled: false)
        #expect(await disabled.check().isEmpty)
        await disabled.scheduleNextCheck()
        #expect(disabledNotes.postedIDs.isEmpty)
        #expect(disabledScheduler.scheduled.isEmpty)

        let (flagged, flaggedNotes, _) = makeChecker(quakes: quakes, flags: [.quakeAlerts: false])
        #expect(await flagged.check().isEmpty)
        #expect(flaggedNotes.postedIDs.isEmpty)
    }

    @Test("Schedules the next check 30 minutes out")
    func schedules() async {
        let (checker, _, scheduler) = makeChecker(quakes: [])
        await checker.scheduleNextCheck()
        #expect(scheduler.scheduled == [Fixtures.referenceDate.addingTimeInterval(30 * 60)])
    }

    @Test("Notification text names the magnitude, place and distance")
    func text() {
        let item = quake("x", magnitude: 4.46, hoursAgo: 1)
        #expect(QuakeAlertChecker.title(for: item).contains("4.5"))
        #expect(QuakeAlertChecker.body(for: item).contains("Test x"))
    }
}

@Suite("Deep links")
struct DeepLinkTests {
    @Test("Parses beach and quake links and rejects unknown ones", arguments: [
        ("coastwatch://beach/coronado", DeepLink.beach("coronado")),
        ("coastwatch://quakes", DeepLink.quakes),
    ])
    func parses(url: String, expected: DeepLink) {
        #expect(DeepLink(url: URL(string: url)!) == expected)
        #expect(DeepLink(url: expected.url) == expected)
    }

    @Test("Unknown beaches and other schemes are ignored")
    func rejects() {
        #expect(DeepLink(url: URL(string: "coastwatch://beach/atlantis")!) == nil)
        #expect(DeepLink(url: URL(string: "https://beach/coronado")!) == nil)
        #expect(DeepLink(url: URL(string: "coastwatch://settings")!) == nil)
    }
}
