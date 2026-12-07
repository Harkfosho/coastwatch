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

    let favorites: FavoritesStore
    private let flags: FeatureFlagStore
    private let location: any LocationProviding
    private let beaches: [Beach]

    init(favorites: FavoritesStore, flags: FeatureFlagStore, location: any LocationProviding, beaches: [Beach] = BeachCatalog.all) {
        self.favorites = favorites
        self.flags = flags
        self.location = location
        self.beaches = beaches
    }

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
