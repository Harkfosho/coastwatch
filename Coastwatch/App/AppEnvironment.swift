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
    let location: any LocationProviding
    let notifications: any NotificationPosting
    let alertPreferences: QuakeAlertPreferences
    let lowTidePreferences: LowTideAlertPreferences
    let alertRefresh: AlertRefresh

    init(
        services: CoastwatchServices,
        defaults: UserDefaults,
        flagSource: any FeatureFlagSource,
        location: any LocationProviding,
        notifications: any NotificationPosting,
        scheduler: any BackgroundScheduling
    ) {
        let resolver = FeatureFlagResolver(source: flagSource, defaults: defaults)
        self.services = services
        self.flags = FeatureFlagStore(resolver: resolver)
        self.favorites = FavoritesStore(defaults: defaults)
        self.location = location
        self.notifications = notifications
        self.alertPreferences = QuakeAlertPreferences(defaults: defaults)
        self.lowTidePreferences = LowTideAlertPreferences(defaults: defaults)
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
                clock: services.clock
            ),
            scheduler: scheduler,
            clock: services.clock
        )
    }

    static func makeForLaunch(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppEnvironment {
        arguments.contains("-ui-testing") ? .uiTesting() : .live()
    }

    static func live() -> AppEnvironment {
        AppEnvironment(
            services: .live(),
            defaults: AppGroup.userDefaults,
            flagSource: BundledFeatureFlagSource(url: Bundle.main.url(forResource: "FeatureFlags", withExtension: "json")),
            location: CoreLocationProvider(),
            notifications: UserNotificationPoster(),
            scheduler: BGTaskBackgroundScheduler()
        )
    }

    /// Recorded API responses, a clock frozen at noon on the recording day, a fixed location
    /// near Imperial Beach, and fresh in-memory-like defaults so every run starts clean.
    static func uiTesting() -> AppEnvironment {
        let suite = "dev.harkirat.coastwatch.ui-testing"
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
        let defaults = UserDefaults(suiteName: "dev.harkirat.coastwatch.preview") ?? .standard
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
