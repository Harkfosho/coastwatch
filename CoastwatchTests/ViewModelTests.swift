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
        location: any LocationProviding = FixedLocationProvider(coordinate: Coordinate(latitude: 32.58, longitude: -117.12)),
        http: any HTTPClient = FixtureHTTPClient(),
        activities: ActivityStore = ActivityStore(defaults: freshDefaults())
    ) -> BeachListViewModel {
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(Fixtures.referenceDate))
        return BeachListViewModel(favorites: FavoritesStore(defaults: freshDefaults()), flags: flags, location: location,
                                  activities: activities, service: services.forecast, clock: services.clock)
    }

    @Test("Ranks beaches after loading, and again for another activity without a request")
    func ranking() async throws {
        let http = CountingFixtureClient()
        let viewModel = makeViewModel(http: http)
        #expect(viewModel.ranking == nil)
        await viewModel.loadRanking()
        #expect(try #require(viewModel.ranking).picks.count == BeachCatalog.all.count)

        let requests = http.requestCount
        viewModel.select(.tidePools)
        let pools = try #require(viewModel.ranking).picks
        #expect(!pools.isEmpty)
        #expect(pools.allSatisfy { $0.beach.amenities.tidePools })
        #expect(http.requestCount == requests)
    }

    @Test("Offline with nothing saved, the ranking says data is missing")
    func rankingOffline() async throws {
        let viewModel = makeViewModel(http: OfflineHTTPClient())
        await viewModel.loadRanking()
        #expect(try #require(viewModel.ranking).isMissingData)
    }

    @Test("The ranking hides while searching, and loads nothing when its flag is off")
    func rankingHidden() async {
        let viewModel = makeViewModel()
        #expect(viewModel.showsBestToday)
        viewModel.searchText = "jolla"
        #expect(!viewModel.showsBestToday)

        let http = CountingFixtureClient()
        let off = makeViewModel(flags: makeFlags([.bestBeachToday: false]), http: http)
        await off.loadRanking()
        #expect(!off.showsBestToday)
        #expect(http.requestCount == 0)
    }

    @Test("Search matches name or neighbourhood, ignoring case")
    func search() {
        let viewModel = makeViewModel()
        viewModel.searchText = "la jolla"
        #expect(viewModel.visibleBeaches.map(\.id) == ["la-jolla-shores", "la-jolla-cove", "windansea"])
        viewModel.searchText = "nowhere"
        #expect(viewModel.visibleBeaches.isEmpty)
    }

    @Test("Filters narrow the list and the ranking to beaches with every chosen feature")
    func filters() async throws {
        let viewModel = makeViewModel()
        await viewModel.loadRanking()
        viewModel.setFilter(.dogs, isOn: true)
        viewModel.setFilter(.tidePools, isOn: true)
        #expect(viewModel.visibleBeaches.map(\.id) == ["tide-beach", "ocean-beach"])
        #expect(try #require(viewModel.ranking).picks.map(\.beach.id).sorted() == ["ocean-beach", "tide-beach"])

        viewModel.searchText = "la jolla"
        #expect(viewModel.visibleBeaches.isEmpty)
        viewModel.searchText = ""
        viewModel.clearFilters()
        #expect(viewModel.visibleBeaches == BeachCatalog.all)
    }

    @Test("Equal beaches rank nearest first when sorted by distance")
    func rankingTiesByDistance() async throws {
        let viewModel = makeViewModel()
        await viewModel.loadRanking()
        await viewModel.toggleNearest()
        #expect(try #require(viewModel.ranking).picks.first?.beach.id == "imperial-beach")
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
        #expect(viewModel.visibleBeaches == BeachCatalog.all)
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

    private func makeViewModel(http: any HTTPClient, flags: FeatureFlagStore = makeFlags(),
                               activities: ActivityStore = ActivityStore(defaults: freshDefaults())) -> BeachDetailViewModel {
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: clock)
        return BeachDetailViewModel(beach: BeachCatalog.defaultBeach, service: services.forecast, flags: flags,
                                    activities: activities, clock: clock)
    }

    @Test("Says when the beach doesn't suit the chosen activity")
    func unsuitable() async {
        let viewModel = makeViewModel(http: FixtureHTTPClient())
        await viewModel.loadIfNeeded()
        #expect(viewModel.unsuitableNote == nil)
        viewModel.select(.tidePools)
        #expect(viewModel.unsuitableNote != nil)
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

    @Test("Choosing an activity rescores without loading, and is saved")
    func activity() async {
        let defaults = freshDefaults()
        let http = CountingFixtureClient()
        let viewModel = makeViewModel(http: http, activities: ActivityStore(defaults: defaults))
        await viewModel.loadIfNeeded()
        let walking = viewModel.daylightScores
        let requests = http.requestCount

        viewModel.select(.surf)

        #expect(viewModel.report?.activity == .surf)
        #expect(viewModel.daylightScores != walking)
        #expect(http.requestCount == requests)
        #expect(ActivityStore.stored(in: defaults) == .surf)
    }

    @Test("The week outlook follows the activity without a request, and marks no best day for an unsuitable one")
    func weekOutlook() async {
        let http = CountingFixtureClient()
        let viewModel = makeViewModel(http: http)
        #expect(viewModel.weekOutlook.isEmpty)
        await viewModel.loadIfNeeded()
        #expect(viewModel.showsWeekOutlook)
        let walking = viewModel.weekOutlook
        #expect(walking.count == 7)
        #expect(viewModel.bestOutlookDay != nil)

        let requests = http.requestCount
        viewModel.select(.surf)
        #expect(viewModel.weekOutlook != walking)
        viewModel.select(.tidePools) // La Jolla Shores has none.
        #expect(viewModel.bestOutlookDay == nil)
        #expect(http.requestCount == requests)
    }

    @Test("The week outlook hides with its own flag or the score's", arguments: [FeatureFlag.weekOutlook, .beachWindowScore])
    func weekOutlookFlag(_ flag: FeatureFlag) {
        #expect(!makeViewModel(http: FixtureHTTPClient(), flags: makeFlags([flag: false])).showsWeekOutlook)
    }

    private func loadedViewModel(at time: String) async -> BeachDetailViewModel {
        let clock = FixedDateProvider(pacific(time))
        let services = CoastwatchServices(http: FixtureHTTPClient(), cache: InMemoryCacheStore(), clock: clock)
        let viewModel = BeachDetailViewModel(beach: BeachCatalog.defaultBeach, service: services.forecast, flags: makeFlags(),
                                             activities: ActivityStore(defaults: freshDefaults()), clock: clock)
        await viewModel.loadIfNeeded()
        return viewModel
    }

    @Test("After dark the day is over, but before sunrise it isn't", arguments: [
        ("2026-12-06 05:00", true), ("2026-12-06 12:00", true), ("2026-12-06 18:00", false), ("2026-12-06 23:30", false),
    ])
    func daylightLeft(time: String, expected: Bool) async {
        let viewModel = await loadedViewModel(at: time)
        #expect(!viewModel.daylightScores.isEmpty)
        #expect(viewModel.hasDaylightLeft == expected)
    }

    @Test("A best window that has already ended isn't recommended")
    func finishedWindow() async throws {
        let morning = try #require(await loadedViewModel(at: "2026-12-06 06:00").bestWindow)
        #expect(morning.end > pacific("2026-12-06 12:00"))
        #expect(await loadedViewModel(at: "2026-12-06 18:00").bestWindow == nil)
    }

    @Test("With the activities flag off, a saved choice is ignored")
    func activitiesFlagOff() async {
        let activities = ActivityStore(defaults: freshDefaults())
        activities.select(.surf)
        let viewModel = makeViewModel(http: FixtureHTTPClient(), flags: makeFlags([.activityModes: false]), activities: activities)
        await viewModel.loadIfNeeded()
        #expect(!viewModel.showsActivities)
        #expect(viewModel.report?.activity == .walk)
    }

    @Test("A quiet day shows low rip current risk and keeps the score first")
    func quietDay() async {
        let viewModel = makeViewModel(http: FixtureHTTPClient())
        await viewModel.loadIfNeeded()
        #expect(viewModel.alerts.isEmpty)
        #expect(viewModel.ripCurrentRisk == .low)
        #expect(!viewModel.alertsAreUnverified)
        #expect(!viewModel.safetyComesFirst)
    }

    @Test("Alerts move the safety card to the top, including ones that start later")
    func hazards() async {
        let viewModel = makeViewModel(http: HazardFixtureClient())
        await viewModel.loadIfNeeded()
        #expect(viewModel.alerts.map(\.event) == ["Coastal Flood Advisory", "High Surf Advisory"])
        #expect(viewModel.safetyComesFirst)
        // The recorded forecast is for 25-27 December, so on the 6th the risk is unknown, not low.
        #expect(viewModel.ripCurrentRisk == nil)
    }

    @Test("When alerts can't be loaded the screen says so")
    func alertsOutage() async {
        let viewModel = makeViewModel(http: HazardFixtureClient(alertsFail: true))
        await viewModel.loadIfNeeded()
        #expect(viewModel.alertsAreUnverified)
        #expect(viewModel.safetyComesFirst)
        #expect(viewModel.currentScore != nil)
    }

    @Test("With the safety flag off, no safety information is shown")
    func safetyFlagOff() async {
        let viewModel = makeViewModel(http: HazardFixtureClient(), flags: makeFlags([.safetyAlerts: false]))
        await viewModel.loadIfNeeded()
        #expect(!viewModel.showsSafety)
        #expect(viewModel.alerts.isEmpty)
        #expect(!viewModel.alertsAreUnverified)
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
@Suite("Low-tide countdown")
struct LowTideCountdownTests {
    private func makeViewModel(at time: String = "2026-12-06 12:00", activities: FakeLiveActivities?,
                               flags: FeatureFlagStore = makeFlags()) async -> BeachDetailViewModel {
        let clock = FixedDateProvider(pacific(time))
        let services = CoastwatchServices(http: FixtureHTTPClient(), cache: InMemoryCacheStore(), clock: clock)
        let viewModel = BeachDetailViewModel(beach: BeachCatalog.defaultBeach, service: services.forecast, flags: flags,
                                             activities: ActivityStore(defaults: freshDefaults()), clock: clock, liveActivities: activities)
        await viewModel.loadIfNeeded()
        return viewModel
    }

    @Test("Starts a countdown to the next low, not the next high, and stops it again")
    func startAndStop() async throws {
        let activities = FakeLiveActivities()
        let viewModel = await makeViewModel(activities: activities)
        #expect(viewModel.showsLowTideCountdown)
        // At noon the next extreme is the 14:04 low; it must be a low even when a high comes first.
        #expect(viewModel.nextLow?.time == pacific("2026-12-06 14:04"))

        await viewModel.toggleLowTideCountdown()
        #expect(viewModel.isTrackingLowTide)
        #expect(activities.started.map(\.low.kind) == [.low])
        #expect(activities.started.first?.beachID == BeachCatalog.defaultBeach.id)

        await viewModel.toggleLowTideCountdown()
        #expect(!viewModel.isTrackingLowTide)
        #expect(!activities.isTrackingLowTide(beachID: BeachCatalog.defaultBeach.id))
    }

    @Test("Picks the low after a high when the high is next")
    func skipsHigh() async {
        // 15:00: next extreme is the 20:31 high, next low is 00:54 tomorrow.
        let viewModel = await makeViewModel(at: "2026-12-06 15:00", activities: FakeLiveActivities())
        #expect(viewModel.nextExtreme?.kind == .high)
        #expect(viewModel.nextLow?.time == pacific("2026-12-07 00:54"))
    }

    @Test("Explains when Live Activities are off or the low is more than 8 hours away")
    func problems() async {
        let disabled = FakeLiveActivities()
        disabled.enabled = false
        let off = await makeViewModel(activities: disabled)
        await off.toggleLowTideCountdown()
        #expect(off.liveActivityProblem == .disabled)
        #expect(!off.isTrackingLowTide)

        let activities = FakeLiveActivities()
        let far = await makeViewModel(at: "2026-12-06 14:30", activities: activities)
        await far.toggleLowTideCountdown()
        #expect(far.liveActivityProblem == .tooFarAway)
        #expect(activities.started.isEmpty)
    }

    @Test("Hidden without a controller or with the flag off; picks up an activity already running")
    func visibility() async throws {
        #expect(await !makeViewModel(activities: nil).showsLowTideCountdown)
        #expect(await !makeViewModel(activities: FakeLiveActivities(), flags: makeFlags([.lowTideLiveActivity: false])).showsLowTideCountdown)

        let activities = FakeLiveActivities()
        try await activities.startLowTide(beach: BeachCatalog.defaultBeach, low: TideExtreme(time: .now, heightMeters: 0, kind: .low))
        #expect(await makeViewModel(activities: activities).isTrackingLowTide)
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
        let (viewModel, scheduler, preferences, _) = makeViewModelWithLowTides(granted: granted, flags: flags, cache: cache)
        return (viewModel, scheduler, preferences)
    }

    private func makeViewModelWithLowTides(granted: Bool, flags: FeatureFlagStore = makeFlags(), cache: any CacheStore = InMemoryCacheStore())
        -> (SettingsViewModel, RecordingScheduler, QuakeAlertPreferences, LowTideAlertPreferences) {
        let defaults = freshDefaults()
        let preferences = QuakeAlertPreferences(defaults: defaults)
        let lowTidePreferences = LowTideAlertPreferences(defaults: defaults)
        let scheduler = RecordingScheduler()
        let notifications = RecordingNotifications(granted: granted)
        let refresh = makeAlertRefresh(quakes: [], quakePreferences: preferences, lowTidePreferences: lowTidePreferences,
                                       flags: flags.resolver, notifications: notifications, scheduler: scheduler)
        let viewModel = SettingsViewModel(flags: flags, cache: cache, preferences: preferences,
                                          lowTidePreferences: lowTidePreferences,
                                          notifications: notifications, alertRefresh: refresh)
        return (viewModel, scheduler, preferences, lowTidePreferences)
    }

    @Test("Low-tide alerts: permission, saved beach and threshold, and a scheduled check")
    func enableLowTideAlerts() async {
        let (viewModel, scheduler, _, preferences) = makeViewModelWithLowTides(granted: true)
        #expect(viewModel.showsLowTideSettings)
        await viewModel.setLowTideAlertsEnabled(true)
        viewModel.setLowTideBeach("torrey-pines")
        viewModel.setLowTideThreshold(-0.3)
        #expect(preferences.settings == LowTideAlertSettings(isEnabled: true, thresholdMeters: -0.3, beachID: "torrey-pines"))
        #expect(viewModel.lowTideSettings == preferences.settings)
        #expect(scheduler.scheduled.count == 1)
    }

    @Test("Low-tide alerts stay off when notifications are denied, and hide with the flag")
    func lowTideDeniedAndFlagged() async {
        let (viewModel, scheduler, _, preferences) = makeViewModelWithLowTides(granted: false)
        await viewModel.setLowTideAlertsEnabled(true)
        #expect(!preferences.settings.isEnabled)
        #expect(viewModel.notificationsDenied)
        #expect(scheduler.scheduled.isEmpty)

        let (hidden, _, _, _) = makeViewModelWithLowTides(granted: true, flags: makeFlags([.lowTideAlerts: false]))
        #expect(!hidden.showsLowTideSettings)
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
            notifications: notifications, clock: FixedDateProvider(Fixtures.referenceDate)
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
        let (disabled, disabledNotes, _) = makeChecker(quakes: quakes, enabled: false)
        #expect(await disabled.check().isEmpty)
        #expect(disabledNotes.postedIDs.isEmpty)

        let (flagged, flaggedNotes, _) = makeChecker(quakes: quakes, flags: [.quakeAlerts: false])
        #expect(await flagged.check().isEmpty)
        #expect(flaggedNotes.postedIDs.isEmpty)
    }

    @Test("Notification text names the magnitude, place and distance")
    func text() {
        let item = quake("x", magnitude: 4.46, hoursAgo: 1)
        #expect(QuakeAlertChecker.title(for: item).contains("4.5"))
        #expect(QuakeAlertChecker.body(for: item).contains("Test x"))
    }
}

@Suite("LowTideAlertChecker")
struct LowTideAlertCheckerTests {
    private func makeChecker(enabled: Bool = true, threshold: Double = -0.15, flags: [FeatureFlag: Bool] = [:],
                             http: any HTTPClient = FixtureHTTPClient(), reminders: [TidePoolReminder] = [])
        -> (LowTideAlertChecker, RecordingNotifications) {
        let defaults = freshDefaults()
        let preferences = LowTideAlertPreferences(defaults: defaults)
        preferences.settings = LowTideAlertSettings(isEnabled: enabled, thresholdMeters: threshold, beachID: "la-jolla-shores")
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(Fixtures.referenceDate))
        let notifications = RecordingNotifications()
        let resolver = FeatureFlagResolver(source: StaticFeatureFlagSource(flags), defaults: defaults)
        let store = TidePoolReminderStore(defaults: defaults)
        store.reminders = reminders
        let checker = LowTideAlertChecker(
            tides: services.tides, weather: services.weather, preferences: preferences,
            flags: resolver, notifications: notifications, clock: services.clock,
            reminders: TidePoolReminders(store: store, flags: resolver, notifications: notifications, clock: services.clock)
        )
        return (checker, notifications)
    }

    @Test("Notifies once about the recorded afternoon low, linking to the beach")
    func postsOnce() async throws {
        // The fixture has a −0.151 m low at 14:04 on the recording day; the clock is at noon.
        let (checker, notifications) = makeChecker()
        let first = await checker.check()
        let alert = try #require(first.first)
        #expect(first.count == 1)
        #expect(alert.low.time == pacific("2026-12-06 14:04"))
        #expect(notifications.postedIDs == [alert.id])
        #expect(notifications.postedLinks == [.beach("la-jolla-shores")])
        #expect(await checker.check().isEmpty)
        #expect(notifications.postedIDs.count == 1)
        #expect(LowTideAlertChecker.title(for: alert).contains(alert.beach.name))
    }

    @Test("A low with a tide pool reminder isn't announced again, unless the planner is off")
    func skipsReminded() async {
        let low = TideExtreme(time: pacific("2026-12-06 14:04"), heightMeters: -0.151, kind: .low)
        let reminder = TidePoolReminder(beachID: "la-jolla-shores", low: low)
        #expect(await makeChecker(reminders: [reminder]).0.check().isEmpty)
        #expect(await makeChecker(flags: [.tidePoolPlanner: false], reminders: [reminder]).0.check().count == 1)
    }

    @Test("A stricter threshold, disabled settings or the flag off post nothing")
    func inactive() async {
        let (strict, strictNotes) = makeChecker(threshold: -0.3)
        #expect(await strict.check().isEmpty)
        #expect(strictNotes.postedIDs.isEmpty)
        let (disabled, _) = makeChecker(enabled: false)
        #expect(!disabled.isActive)
        #expect(await disabled.check().isEmpty)
        let (flagged, _) = makeChecker(flags: [.lowTideAlerts: false])
        #expect(!flagged.isActive)
        #expect(await flagged.check().isEmpty)
    }

    @Test("Offline with nothing cached posts nothing and does not throw")
    func offline() async {
        let (checker, notifications) = makeChecker(http: OfflineHTTPClient())
        #expect(await checker.check().isEmpty)
        #expect(notifications.postedIDs.isEmpty)
    }
}

@Suite("AlertRefresh")
struct AlertRefreshTests {
    @Test("Schedules the next check 30 minutes out while any alert is on")
    func schedules() async {
        for (quakeOn, lowTideOn) in [(true, false), (false, true), (false, false)] {
            let defaults = freshDefaults()
            let quakePreferences = QuakeAlertPreferences(defaults: defaults)
            quakePreferences.settings = QuakeAlertSettings(isEnabled: quakeOn)
            let lowTidePreferences = LowTideAlertPreferences(defaults: defaults)
            lowTidePreferences.settings = LowTideAlertSettings(isEnabled: lowTideOn)
            let scheduler = RecordingScheduler()
            let refresh = makeAlertRefresh(quakes: [], quakePreferences: quakePreferences, lowTidePreferences: lowTidePreferences,
                                           flags: FeatureFlagResolver(source: StaticFeatureFlagSource([:]), defaults: defaults),
                                           notifications: RecordingNotifications(), scheduler: scheduler)
            await refresh.scheduleNextCheck()
            let expected = quakeOn || lowTideOn ? [Fixtures.referenceDate.addingTimeInterval(30 * 60)] : []
            #expect(scheduler.scheduled == expected)
        }
    }

    @Test("The remote kill switch stops every check and reschedule, despite local overrides")
    func killSwitch() async {
        let defaults = freshDefaults()
        let quakePreferences = QuakeAlertPreferences(defaults: defaults)
        quakePreferences.settings = QuakeAlertSettings(isEnabled: true)
        let lowTidePreferences = LowTideAlertPreferences(defaults: defaults)
        lowTidePreferences.settings = LowTideAlertSettings(isEnabled: true)
        let snapshots = RemoteFlagSnapshotStore(defaults: defaults)
        snapshots.snapshot = RemoteFlagSnapshot(flags: [:], alertsKillSwitch: true)
        let flags = FeatureFlagResolver(source: RemoteFeatureFlagSource(fallback: StaticFeatureFlagSource([:]), store: snapshots),
                                        defaults: defaults)
        flags.setOverride(true, for: .quakeAlerts)
        flags.setOverride(true, for: .lowTideAlerts)
        let notifications = RecordingNotifications()
        let scheduler = RecordingScheduler()
        let refresh = makeAlertRefresh(quakes: [quake("near-strong", magnitude: 4.5, hoursAgo: 1)],
                                       quakePreferences: quakePreferences, lowTidePreferences: lowTidePreferences,
                                       flags: flags, notifications: notifications, scheduler: scheduler)
        #expect(!refresh.isActive)
        await refresh.run()
        await refresh.scheduleNextCheck()
        #expect(notifications.postedIDs.isEmpty)
        #expect(scheduler.scheduled.isEmpty)
    }

    @Test("One run checks both quakes and low tides")
    func runsBoth() async {
        let defaults = freshDefaults()
        let quakePreferences = QuakeAlertPreferences(defaults: defaults)
        quakePreferences.settings = QuakeAlertSettings(isEnabled: true)
        let lowTidePreferences = LowTideAlertPreferences(defaults: defaults)
        lowTidePreferences.settings = LowTideAlertSettings(isEnabled: true)
        let notifications = RecordingNotifications()
        let refresh = makeAlertRefresh(quakes: [quake("near-strong", magnitude: 4.5, hoursAgo: 1)],
                                       quakePreferences: quakePreferences, lowTidePreferences: lowTidePreferences,
                                       flags: FeatureFlagResolver(source: StaticFeatureFlagSource([:]), defaults: defaults),
                                       notifications: notifications, scheduler: RecordingScheduler())
        await refresh.run()
        #expect(Set(notifications.postedLinks) == [.quakes, .beach(BeachCatalog.defaultBeach.id)])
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
