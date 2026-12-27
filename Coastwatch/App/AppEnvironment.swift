import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Observation

/// The app's dependency container, built once at launch and passed down explicitly.
/// `-ui-testing` swaps every outside dependency (network, clock, location, storage) for a fake.
@MainActor
@Observable
final class AppEnvironment {
    let services: CoastwatchServices
    let flags: FeatureFlagStore
    let favorites: FavoritesStore
    let activities: ActivityStore
    let location: any LocationProviding
    let notifications: any NotificationPosting
    let alertPreferences: QuakeAlertPreferences
    let lowTidePreferences: LowTideAlertPreferences
    let tidePoolReminders: TidePoolReminders
    let alertRefresh: AlertRefresh
    /// Nil in tests, previews and UI-test runs, which never touch the network.
    let remoteFlags: RemoteFeatureFlagFetcher?
    /// Nil where ActivityKit should not run (UI tests and previews); the countdown button is then hidden.
    let liveActivities: (any LiveActivityControlling)?

    init(
        services: CoastwatchServices,
        defaults: UserDefaults,
        flagSource: any FeatureFlagSource,
        location: any LocationProviding,
        notifications: any NotificationPosting,
        scheduler: any BackgroundScheduling,
        remoteFlags: RemoteFeatureFlagFetcher? = nil,
        liveActivities: (any LiveActivityControlling)? = nil
    ) {
        let resolver = FeatureFlagResolver(source: flagSource, defaults: defaults)
        self.services = services
        self.flags = FeatureFlagStore(resolver: resolver)
        self.favorites = FavoritesStore(defaults: defaults)
        self.activities = ActivityStore(defaults: defaults)
        self.location = location
        self.notifications = notifications
        self.alertPreferences = QuakeAlertPreferences(defaults: defaults)
        self.lowTidePreferences = LowTideAlertPreferences(defaults: defaults)
        self.tidePoolReminders = TidePoolReminders(
            store: TidePoolReminderStore(defaults: defaults), flags: resolver, notifications: notifications, clock: services.clock)
        self.alertRefresh = AlertRefresh(
            quakes: QuakeAlertChecker(
                quakes: services.quakes,
                preferences: alertPreferences,
                flags: resolver,
                notifications: notifications,
                clock: services.clock
            ),
            lowTides: LowTideAlertChecker(
                tides: services.tides,
                weather: services.weather,
                preferences: lowTidePreferences,
                flags: resolver,
                notifications: notifications,
                clock: services.clock,
                reminders: tidePoolReminders
            ),
            reminders: tidePoolReminders,
            scheduler: scheduler,
            clock: services.clock,
            remoteFlags: remoteFlags
        )
        self.remoteFlags = remoteFlags
        self.liveActivities = liveActivities
    }

    /// Fetches the remote flag file (at most hourly) and updates every screen.
    func refreshRemoteFlags() async {
        guard let remoteFlags else { return }
        if await remoteFlags.refresh() { flags.reload() }
    }

    static func makeForLaunch(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppEnvironment {
        arguments.contains("-ui-testing") ? .uiTesting() : .live()
    }

    static func live() -> AppEnvironment {
        let services = CoastwatchServices.live()
        let defaults = AppGroup.userDefaults
        let snapshots = RemoteFlagSnapshotStore(defaults: defaults)
        return AppEnvironment(
            services: services,
            defaults: defaults,
            flagSource: RemoteFeatureFlagSource(
                fallback: BundledFeatureFlagSource(url: Bundle.main.url(forResource: "FeatureFlags", withExtension: "json")),
                store: snapshots
            ),
            location: CoreLocationProvider(),
            notifications: UserNotificationPoster(),
            scheduler: BGTaskBackgroundScheduler(),
            remoteFlags: RemoteFeatureFlagFetcher(
                url: remoteFlagsURL(),
                http: URLSessionHTTPClient(),
                loader: CachedLoader(store: services.cache, clock: services.clock),
                store: snapshots
            ),
            liveActivities: ActivityKitLiveActivities()
        )
    }

    /// Debug builds accept `-remoteFlagsURL <url>` to try a flag file before committing it.
    private static func remoteFlagsURL() -> URL {
        #if DEBUG
        if let text = UserDefaults.standard.string(forKey: "remoteFlagsURL"), let url = URL(string: text) {
            return url
        }
        #endif
        return RemoteFeatureFlagFetcher.defaultURL
    }

    /// Recorded API responses, a clock frozen at noon on the recording day, a fixed location
    /// near Imperial Beach, and fresh in-memory-like defaults so every run starts clean.
    static func uiTesting() -> AppEnvironment {
        let suite = "app.coastwatch.ui-testing"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return AppEnvironment(
            services: Fixtures.services(),
            defaults: defaults,
            flagSource: BundledFeatureFlagSource(url: Bundle.main.url(forResource: "FeatureFlags", withExtension: "json")),
            location: FixedLocationProvider(coordinate: Coordinate(latitude: 32.585, longitude: -117.12)),
            notifications: NoopNotificationPoster(),
            scheduler: NoopBackgroundScheduler()
        )
    }

    /// For SwiftUI previews.
    static func preview() -> AppEnvironment {
        let defaults = UserDefaults(suiteName: "app.coastwatch.preview") ?? .standard
        return AppEnvironment(
            services: Fixtures.services(),
            defaults: defaults,
            flagSource: StaticFeatureFlagSource([:]),
            location: FixedLocationProvider(coordinate: .sanDiego),
            notifications: NoopNotificationPoster(),
            scheduler: NoopBackgroundScheduler()
        )
    }
}
