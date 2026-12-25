import CoastwatchCore
import Foundation
import Observation

@MainActor
@Observable
final class BeachListViewModel {
    enum LocationStatus: Equatable {
        case idle
        case locating
        case located(Coordinate)
        case denied
        case failed
    }

    var searchText = ""
    private(set) var locationStatus: LocationStatus = .idle
    /// Every beach, for the ranking. Nil until the first load finishes.
    private var reports: [BeachReport]?

    let favorites: FavoritesStore
    private let flags: FeatureFlagStore
    private let activities: ActivityStore
    private let service: BeachForecastService
    private let clock: any DateProviding
    private let location: any LocationProviding
    private let beaches: [Beach]

    init(favorites: FavoritesStore, flags: FeatureFlagStore, location: any LocationProviding,
         activities: ActivityStore, service: BeachForecastService, clock: any DateProviding,
         beaches: [Beach] = BeachCatalog.all) {
        self.favorites = favorites
        self.flags = flags
        self.location = location
        self.beaches = beaches
        self.activities = activities
        self.service = service
        self.clock = clock
    }

    // MARK: - Best today

    /// Hidden while searching, so results start at the top.
    var showsBestToday: Bool { isRankingEnabled && searchText.trimmingCharacters(in: .whitespaces).isEmpty }
    var showsActivities: Bool { flags.isEnabled(.activityModes) }
    var activity: BeachActivity { showsActivities ? activities.activity : .walk }

    var ranking: BeachRanking? {
        reports.map { BeachRanking(reports: $0.map { $0.rescored(for: activity) }, now: clock.now()) }
    }

    private var isRankingEnabled: Bool { flags.isEnabled(.beachWindowScore) && flags.isEnabled(.bestBeachToday) }

    /// Cheap to call whenever the screen appears: data that is still fresh comes from the cache.
    func loadRanking() async {
        await loadRanking(.returnCacheElseLoad)
    }

    func refresh() async {
        await loadRanking(.reloadIgnoringCache)
    }

    func select(_ activity: BeachActivity) {
        activities.select(activity)
    }

    private func loadRanking(_ policy: RefreshPolicy) async {
        guard isRankingEnabled else { return }
        let loaded = await service.reports(for: beaches, activity: activity, includesSafety: flags.isEnabled(.safetyAlerts), policy: policy)
        // Leaving the screen cancels its load; keep what was there instead of a screen of failures.
        guard !Task.isCancelled else { return }
        reports = loaded
    }

    // MARK: - List

    var isNearestAvailable: Bool { flags.isEnabled(.nearestBeach) }

    var isSortedByDistance: Bool {
        guard isNearestAvailable, case .located = locationStatus else { return false }
        return true
    }

    var favoriteBeaches: [Beach] { visibleBeaches.filter(favorites.contains) }
    var otherBeaches: [Beach] { visibleBeaches.filter { !favorites.contains($0) } }

    /// Search-filtered, and nearest-first once a location is known.
    var visibleBeaches: [Beach] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let matching = query.isEmpty ? beaches : beaches.filter {
            $0.name.localizedStandardContains(query) || $0.neighborhood.localizedStandardContains(query)
        }
        if isSortedByDistance, case .located(let origin) = locationStatus {
            return BeachCatalog.sortedByDistance(from: origin, beaches: matching)
        }
        return matching
    }

    func distanceKilometers(to beach: Beach) -> Double? {
        guard isSortedByDistance, case .located(let origin) = locationStatus else { return nil }
        return beach.coordinate.distanceKilometers(to: origin)
    }

    func toggleFavorite(_ beach: Beach) {
        favorites.toggle(beach)
    }

    func toggleNearest() async {
        if isSortedByDistance {
            locationStatus = .idle
            return
        }
        locationStatus = .locating
        do {
            locationStatus = .located(try await location.currentCoordinate())
        } catch LocationError.denied {
            locationStatus = .denied
        } catch {
            locationStatus = .failed
        }
    }
}
