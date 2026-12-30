import Foundation

public struct Coordinate: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Downtown San Diego, the reference point for "nearby" earthquakes.
    public static let sanDiego = Coordinate(latitude: 32.7157, longitude: -117.1611)

    /// Great-circle distance in kilometres (haversine).
    public func distanceKilometers(to other: Coordinate) -> Double {
        let earthRadius = 6_371.0
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let dLat = (other.latitude - latitude) * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return earthRadius * 2 * atan2(sqrt(a), sqrt(1 - a))
    }
}

/// A NOAA tide-prediction station. Only "harmonic" stations publish hourly predictions.
public struct TideStation: Codable, Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    public static let laJolla = TideStation(id: "9410230", name: "La Jolla (Scripps Pier)")
    public static let missionBay = TideStation(id: "9410196", name: "Mission Bay")
    public static let sanDiegoBay = TideStation(id: "9410170", name: "San Diego Bay (Broadway)")
}

public struct Beach: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let neighborhood: String
    public let coordinate: Coordinate
    public let tideStation: TideStation
    public let amenities: BeachAmenities

    public init(id: String, name: String, neighborhood: String, coordinate: Coordinate, tideStation: TideStation,
                amenities: BeachAmenities = BeachAmenities()) {
        self.id = id
        self.name = name
        self.neighborhood = neighborhood
        self.coordinate = coordinate
        self.tideStation = tideStation
        self.amenities = amenities
    }
}

extension Beach {
    /// Beaches the county closes so often, mostly for sewage from the Tijuana River, that the app
    /// won't recommend going in the water without a live status. From the state's Beach Watch
    /// records for 2025: Imperial Beach was closed on about 340 days, Silver Strand on 185 and
    /// Coronado's city beaches on about 108. No other beach in the catalog was closed on more than 4.
    public var hasFrequentClosures: Bool {
        ["imperial-beach", "silver-strand", "coronado"].contains(id)
    }

    /// Beaches where the county often advises against water contact because of bacteria. La Jolla
    /// Cove was under an advisory on 148 days in 2025. The next highest, Cardiff, had 86.
    public var hasFrequentAdvisories: Bool { id == "la-jolla-cove" }

    /// Too often unsafe to recommend for the water without a live status.
    public var hasPoorWaterHistory: Bool { hasFrequentClosures || hasFrequentAdvisories }
}

/// The beaches the app knows about, north to south. Each maps to its nearest harmonic tide station.
public enum BeachCatalog {
    public static let all: [Beach] = [
        Beach(id: "oceanside", name: "Oceanside", neighborhood: "Oceanside Pier",
              coordinate: Coordinate(latitude: 33.1941, longitude: -117.3860), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, dogs: .notAllowed)),
        Beach(id: "carlsbad", name: "Carlsbad State Beach", neighborhood: "Tamarack",
              coordinate: Coordinate(latitude: 33.1477, longitude: -117.3464), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, lifeguards: true, wheelchairAccess: true, dogs: .notAllowed)),
        Beach(id: "south-ponto", name: "South Ponto", neighborhood: "Carlsbad",
              coordinate: Coordinate(latitude: 33.0865, longitude: -117.3130), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, lifeguards: true, wheelchairAccess: true, fee: true, dogs: .notAllowed)),
        Beach(id: "moonlight", name: "Moonlight Beach", neighborhood: "Encinitas",
              coordinate: Coordinate(latitude: 33.0478, longitude: -117.2980), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, dogs: .notAllowed)),
        Beach(id: "swamis", name: "Swami's", neighborhood: "Encinitas",
              coordinate: Coordinate(latitude: 33.0349, longitude: -117.2925), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, tidePools: true, dogs: .notAllowed)),
        Beach(id: "cardiff", name: "Cardiff State Beach", neighborhood: "Cardiff-by-the-Sea",
              coordinate: Coordinate(latitude: 33.0029, longitude: -117.2785), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, fee: true, dogs: .leashedInSomeAreas)),
        Beach(id: "tide-beach", name: "Tide Beach", neighborhood: "Solana Beach",
              coordinate: Coordinate(latitude: 32.9977, longitude: -117.2765), tideStation: .laJolla,
              amenities: BeachAmenities(showers: true, lifeguards: true, tidePools: true, dogs: .leashedNorthOfStairs)),
        Beach(id: "fletcher-cove", name: "Fletcher Cove", neighborhood: "Solana Beach",
              coordinate: Coordinate(latitude: 32.9913, longitude: -117.2745), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, dogs: .notAllowed)),
        Beach(id: "del-mar", name: "Del Mar", neighborhood: "Powerhouse Park",
              coordinate: Coordinate(latitude: 32.9590, longitude: -117.2690), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, fee: true, dogs: .leashedOutsideSummer)),
        Beach(id: "torrey-pines", name: "Torrey Pines", neighborhood: "Near Del Mar",
              coordinate: Coordinate(latitude: 32.9330, longitude: -117.2600), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, fee: true, dogs: .notAllowed)),
        Beach(id: "la-jolla-shores", name: "La Jolla Shores", neighborhood: "La Jolla",
              coordinate: Coordinate(latitude: 32.8572, longitude: -117.2570), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, dogs: .leashedOutsideMidday)),
        Beach(id: "la-jolla-cove", name: "La Jolla Cove", neighborhood: "La Jolla",
              coordinate: Coordinate(latitude: 32.8503, longitude: -117.2730), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, dogs: .notAllowed)),
        Beach(id: "windansea", name: "Windansea", neighborhood: "La Jolla",
              coordinate: Coordinate(latitude: 32.8302, longitude: -117.2810), tideStation: .laJolla,
              amenities: BeachAmenities(restrooms: true, lifeguards: true, dogs: .leashedOutsideMidday)),
        Beach(id: "tourmaline", name: "Tourmaline", neighborhood: "North Pacific Beach",
              coordinate: Coordinate(latitude: 32.8052, longitude: -117.2630), tideStation: .missionBay,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, dogs: .leashedOutsideMidday)),
        Beach(id: "pacific-beach", name: "Pacific Beach", neighborhood: "Crystal Pier",
              coordinate: Coordinate(latitude: 32.7963, longitude: -117.2577), tideStation: .missionBay,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, dogs: .leashedOutsideMidday)),
        Beach(id: "mission-beach", name: "Mission Beach", neighborhood: "Belmont Park",
              coordinate: Coordinate(latitude: 32.7708, longitude: -117.2522), tideStation: .missionBay,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, dogs: .leashedOutsideMidday)),
        Beach(id: "ocean-beach", name: "Ocean Beach", neighborhood: "OB Pier",
              coordinate: Coordinate(latitude: 32.7495, longitude: -117.2525), tideStation: .missionBay,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, tidePools: true, dogs: .dogBeachAtNorthEnd)),
        Beach(id: "coronado", name: "Coronado", neighborhood: "Hotel del Coronado",
              coordinate: Coordinate(latitude: 32.6823, longitude: -117.1890), tideStation: .sanDiegoBay,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, dogs: .dogBeachAtNorthEnd)),
        Beach(id: "silver-strand", name: "Silver Strand", neighborhood: "South of Coronado",
              coordinate: Coordinate(latitude: 32.6310, longitude: -117.1420), tideStation: .sanDiegoBay,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, fee: true, dogs: .notAllowed)),
        Beach(id: "imperial-beach", name: "Imperial Beach", neighborhood: "South Bay",
              coordinate: Coordinate(latitude: 32.5795, longitude: -117.1335), tideStation: .sanDiegoBay,
              amenities: BeachAmenities(restrooms: true, showers: true, lifeguards: true, wheelchairAccess: true, beachWheelchairs: true, dogs: .leashedAwayFromPier)),
    ]

    public static let defaultBeach: Beach = beach(id: "la-jolla-shores") ?? all[0]

    public static func beach(id: String) -> Beach? {
        all.first { $0.id == id }
    }

    /// Beaches ordered by distance from `origin`, nearest first.
    public static func sortedByDistance(from origin: Coordinate, beaches: [Beach] = all) -> [Beach] {
        beaches.sorted { $0.coordinate.distanceKilometers(to: origin) < $1.coordinate.distanceKilometers(to: origin) }
    }
}
