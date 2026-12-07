import Foundation

public protocol QuakeRepository: Sendable {
    func quakes(matching query: QuakeQuery, policy: RefreshPolicy) async throws -> Cached<[Quake]>
}

/// USGS FDSN event service. Earthquake data is live, so it is cached for only 10 minutes.
public struct USGSQuakeRepository: QuakeRepository {
    public static let maxAge: TimeInterval = 10 * 60
    static let baseURL = "https://earthquake.usgs.gov/fdsnws/event/1/query"

    private let http: any HTTPClient
    private let loader: CachedLoader

    public init(http: any HTTPClient, loader: CachedLoader) {
        self.http = http
        self.loader = loader
    }

    public func quakes(matching query: QuakeQuery, policy: RefreshPolicy) async throws -> Cached<[Quake]> {
        let http = self.http
        let start = loader.clock.now().addingTimeInterval(-Double(query.lookbackDays) * 86_400)
        let key = String(format: "quakes.%.3f,%.3f.r%.0f.m%.1f.d%d",
                         query.center.latitude, query.center.longitude,
                         query.radiusKilometers, query.minimumMagnitude, query.lookbackDays)
        return try await loader.load(key: key, maxAge: Self.maxAge, policy: policy) {
            let data = try await http.data(for: .get(try Self.url(for: query, start: start)))
            return try Self.decode(data)
        }
    }

    static func url(for query: QuakeQuery, start: Date) throws -> URL {
        try URLComponents.url(baseURL, [
            "format": "geojson",
            "latitude": String(format: "%.4f", query.center.latitude),
            "longitude": String(format: "%.4f", query.center.longitude),
            "maxradiuskm": String(format: "%.0f", query.radiusKilometers),
            "minmagnitude": String(format: "%.1f", query.minimumMagnitude),
            "orderby": "time",
            "starttime": start.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)),
        ])
    }

    /// Decodes a GeoJSON FeatureCollection. Events without a magnitude are skipped.
    static func decode(_ data: Data) throws -> [Quake] {
        struct Collection: Decodable {
            struct Feature: Decodable {
                struct Properties: Decodable {
                    let mag: Double?
                    let place: String?
                    let time: Int64
                    let url: String?
                }
                struct Geometry: Decodable { let coordinates: [Double] }
                let id: String
                let properties: Properties
                let geometry: Geometry
            }
            let features: [Feature]
        }
        return try JSONDecoder().decode(Collection.self, from: data).features.compactMap { feature in
            guard let magnitude = feature.properties.mag, feature.geometry.coordinates.count >= 2 else { return nil }
            let coordinates = feature.geometry.coordinates
            return Quake(
                id: feature.id,
                magnitude: magnitude,
                place: feature.properties.place ?? "Unknown location",
                time: Date(timeIntervalSince1970: Double(feature.properties.time) / 1_000),
                coordinate: Coordinate(latitude: coordinates[1], longitude: coordinates[0]),
                depthKilometers: coordinates[safe: 2] ?? 0,
                detailURL: feature.properties.url.flatMap(URL.init(string:))
            )
        }
        .sorted { $0.time > $1.time }
    }
}
