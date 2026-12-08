import AppIntents
import CoastwatchCore

/// A beach as Siri, Shortcuts and widget configuration see it.
struct BeachEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Beach"
    static let defaultQuery = BeachEntityQuery()

    let id: String
    let name: String
    let neighborhood: String

    init(_ beach: Beach) {
        id = beach.id
        name = beach.name
        neighborhood = beach.neighborhood
    }

    var beach: Beach? { BeachCatalog.beach(id: id) }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(neighborhood)")
    }
}

struct BeachEntityQuery: EntityStringQuery {
    func entities(for identifiers: [BeachEntity.ID]) async throws -> [BeachEntity] {
        identifiers.compactMap(BeachCatalog.beach(id:)).map(BeachEntity.init)
    }

    func entities(matching string: String) async throws -> [BeachEntity] {
        BeachCatalog.all
            .filter { $0.name.localizedStandardContains(string) || $0.neighborhood.localizedStandardContains(string) }
            .map(BeachEntity.init)
    }

    func suggestedEntities() async throws -> [BeachEntity] {
        BeachCatalog.all.map(BeachEntity.init)
    }

    func defaultResult() async -> BeachEntity? {
        BeachEntity(FavoritesStore.preferredBeach(in: AppGroup.userDefaults))
    }
}

extension FeatureFlagResolver {
    /// Flags as the widget and intents see them: bundled defaults, the last remote file the app
    /// downloaded, and overrides, all from shared defaults. They never fetch the file themselves.
    static var shared: FeatureFlagResolver {
        FeatureFlagResolver(
            source: RemoteFeatureFlagSource(
                fallback: BundledFeatureFlagSource(url: Bundle.main.url(forResource: "FeatureFlags", withExtension: "json")),
                store: RemoteFlagSnapshotStore(defaults: AppGroup.userDefaults)
            ),
            defaults: AppGroup.userDefaults
        )
    }
}

/// Deep links from the widget into the app, e.g. `coastwatch://beach/la-jolla-shores`.
enum DeepLink: Hashable {
    case beach(String)
    case quakes

    static let scheme = "coastwatch"

    init?(url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host() {
        case "beach":
            guard let id = url.pathComponents.dropFirst().first, BeachCatalog.beach(id: id) != nil else { return nil }
            self = .beach(id)
        case "quakes":
            self = .quakes
        default:
            return nil
        }
    }

    var url: URL {
        switch self {
        case .beach(let id): URL(string: "\(Self.scheme)://beach/\(id)")!
        case .quakes: URL(string: "\(Self.scheme)://quakes")!
        }
    }
}
