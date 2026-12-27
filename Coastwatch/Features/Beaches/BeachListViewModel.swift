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
    /// A beach must have all of these to be listed or ranked.
    private(set) var filters: Set<BeachFeature> = []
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

    /// Hidden while searching, so results start at the top, and when the filters leave nothing to rank.
    var showsBestToday: Bool {
        isRankingEnabled && searchText.trimmingCharacters(in: .whitespaces).isEmpty && !visibleBeaches.isEmpty
    }
    /// Hidden while searching, like the ranking.
    var showsTidePoolPlanner: Bool {
        flags.isEnabled(.tidePoolPlanner) && searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }
    var showsActivities: Bool { flags.isEnabled(.activityModes) }
    var activity: BeachActivity { showsActivities ? activities.activity : .walk }

    /// Ranks the listed beaches, in list order so that ties go to the nearest when sorted by distance.
    var ranking: BeachRanking? {
        guard let reports else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: reports.map { ($0.beach.id, $0) })
        let listed = visibleBeaches.compactMap { byID[$0.id]?.rescored(for: activity) }
        return BeachRanking(reports: listed, now: clock.now())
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

    func setFilter(_ feature: BeachFeature, isOn: Bool) {
        if isOn { filters.insert(feature) } else { filters.remove(feature) }
    }

    func clearFilters() {
        filters = []
    }

    /// Search-filtered, with every chosen feature, and nearest-first once a location is known.
    var visibleBeaches: [Beach] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let matching = beaches.filter { beach in
            filters.allSatisfy(beach.has)
                && (query.isEmpty || beach.name.localizedStandardContains(query) || beach.neighborhood.localizedStandardContains(query))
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
