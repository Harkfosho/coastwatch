import Foundation

/// What a beach offers. Everything except the dog rules comes from the California Coastal
/// Commission's public access data (December 2026); the dog rules come from the city or state
/// park that runs each beach. False means the source doesn't list it.
public struct BeachAmenities: Codable, Hashable, Sendable {
    public let restrooms: Bool
    public let showers: Bool
    /// Hours and seasons vary by beach.
    public let lifeguards: Bool
    /// Some disabled access, not necessarily all the way to the sand.
    public let wheelchairAccess: Bool
    /// Beach wheelchairs to borrow.
    public let beachWheelchairs: Bool
    public let tidePools: Bool
    /// A fee to park or enter. False doesn't promise free parking: many streets have meters.
    public let fee: Bool
    /// Nil when no official rule could be confirmed.
    public let dogs: DogRule?

    public init(restrooms: Bool = false, showers: Bool = false, lifeguards: Bool = false, wheelchairAccess: Bool = false,
                beachWheelchairs: Bool = false, tidePools: Bool = false, fee: Bool = false, dogs: DogRule? = nil) {
        self.restrooms = restrooms
        self.showers = showers
        self.lifeguards = lifeguards
        self.wheelchairAccess = wheelchairAccess
        self.beachWheelchairs = beachWheelchairs
        self.tidePools = tidePools
        self.fee = fee
        self.dogs = dogs
    }
}

/// Dog rules on the sand.
public enum DogRule: String, CaseIterable, Codable, Hashable, Sendable {
    case notAllowed
    /// City of San Diego: leashed, and not from 9 AM to 4 PM (6 PM from April to October).
    case leashedOutsideMidday
    /// A separate dog beach at the north end.
    case dogBeachAtNorthEnd
    /// Cardiff: leashed, in the areas the park allows.
    case leashedInSomeAreas
    /// Del Mar's main beach: leashed, and not from June 16 to Labor Day.
    case leashedOutsideSummer
    /// Imperial Beach: leashed, but not between Imperial Beach Boulevard and Palm Avenue.
    case leashedAwayFromPier
    /// Tide Beach: leashed, from the stairs north to Cardiff.
    case leashedNorthOfStairs

    public var allowsDogs: Bool { self != .notAllowed }
}

/// Something people pick a beach for.
public enum BeachFeature: String, CaseIterable, Identifiable, Sendable {
    case dogs, restrooms, showers, lifeguards, wheelchairAccess, tidePools

    public var id: String { rawValue }
}

extension Beach {
    public func has(_ feature: BeachFeature) -> Bool {
        switch feature {
        case .dogs: amenities.dogs?.allowsDogs ?? false
        case .restrooms: amenities.restrooms
        case .showers: amenities.showers
        case .lifeguards: amenities.lifeguards
        case .wheelchairAccess: amenities.wheelchairAccess
        case .tidePools: amenities.tidePools
        }
    }

    /// Whether to recommend this beach for `activity`, whatever the conditions.
    public func suits(_ activity: BeachActivity) -> Bool {
        // Listed by the state for surfing rather than swimming, or, at Windansea, with a shore
        // break the city warns can injure swimmers.
        let isSurfSpot = ["swamis", "windansea", "tourmaline"].contains(id)
        return switch activity {
        case .walk: true
        case .swim: amenities.lifeguards && !isSurfSpot
        case .family: amenities.lifeguards && amenities.restrooms && !isSurfSpot
        case .surf: id != "la-jolla-cove"
        case .tidePools: amenities.tidePools
        }
    }
}
