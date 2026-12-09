import Foundation

/// The beach shown by the interactive switcher widget, and how its arrows move through beaches.
/// Pure apart from `stored`/`save`, so the cycling rules are unit tested.
public enum BeachSwitcher {
    public enum Direction: String, Codable, Sendable {
        case previous, next
    }

    public static let storageKey = "beachSwitcherBeachID"

    /// Favourites in catalog order, or every beach when there are no favourites.
    public static func rotation(favorites: Set<String>) -> [Beach] {
        let favorites = BeachCatalog.all.filter { favorites.contains($0.id) }
        return favorites.isEmpty ? BeachCatalog.all : favorites
    }

    /// The stored beach if it is still in the rotation (it may have been unfavourited or
    /// removed from the catalog); otherwise the first beach in the rotation.
    public static func current(storedID: String?, favorites: Set<String>) -> Beach {
        let beaches = rotation(favorites: favorites)
        return beaches.first { $0.id == storedID } ?? beaches[0]
    }

    /// One step from the current beach, wrapping around at either end.
    public static func step(from storedID: String?, direction: Direction, favorites: Set<String>) -> Beach {
        let beaches = rotation(favorites: favorites)
        let currentID = current(storedID: storedID, favorites: favorites).id
        let index = beaches.firstIndex { $0.id == currentID } ?? 0
        let offset = direction == .next ? 1 : -1
        return beaches[(index + offset + beaches.count) % beaches.count]
    }

    public static func stored(in defaults: UserDefaults) -> Beach {
        current(storedID: defaults.string(forKey: storageKey), favorites: FavoritesStore.storedIDs(in: defaults))
    }

    /// Moves the stored beach one step and returns the new one.
    @discardableResult
    public static func move(_ direction: Direction, in defaults: UserDefaults) -> Beach {
        let beach = step(from: defaults.string(forKey: storageKey), direction: direction,
                         favorites: FavoritesStore.storedIDs(in: defaults))
        defaults.set(beach.id, forKey: storageKey)
        return beach
    }
}
