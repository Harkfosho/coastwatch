import CoastwatchCore
import CoreLocation
import os

protocol LocationProviding: Sendable {
    /// Asks for When-In-Use permission if needed and returns one fix.
    func currentCoordinate() async throws -> Coordinate
}

enum LocationError: Error, Equatable {
    case denied
    case unavailable
}

/// One-shot location using the async CoreLocation APIs (no delegate juggling).
struct CoreLocationProvider: LocationProviding {
    private static let logger = Logger(subsystem: "dev.harkirat.coastwatch", category: "location")
    var timeout: Duration = .seconds(15)

    func currentCoordinate() async throws -> Coordinate {
        try await withThrowingTaskGroup(of: Coordinate.self) { group in
            group.addTask { try await Self.firstFix() }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw LocationError.unavailable
            }
            defer { group.cancelAll() }
            guard let coordinate = try await group.next() else { throw LocationError.unavailable }
            return coordinate
        }
    }

    private static func firstFix() async throws -> Coordinate {
        // Holding the session prompts for permission and keeps it active while we wait.
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        for try await update in CLLocationUpdate.liveUpdates() {
            if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                logger.notice("Location permission denied")
                throw LocationError.denied
            }
            if let location = update.location {
                return Coordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            }
        }
        throw LocationError.unavailable
    }
}

struct FixedLocationProvider: LocationProviding {
    let coordinate: Coordinate
    func currentCoordinate() async throws -> Coordinate { coordinate }
}
