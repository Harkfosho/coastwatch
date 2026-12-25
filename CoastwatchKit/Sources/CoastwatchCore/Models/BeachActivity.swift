import Foundation

/// What the user is going to the beach for. Each activity scores the same conditions differently.
public enum BeachActivity: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    /// The original beach score, and the default.
    case walk
    case swim
    case surf
    case tidePools
    case family

    public var id: String { rawValue }

    /// Whether polluted water matters. Tide pools count: hands and feet get wet.
    public var involvesWaterContact: Bool { self != .walk }
}
