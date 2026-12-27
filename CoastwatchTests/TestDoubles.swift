@testable import Coastwatch
import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Synchronization

/// Every request fails as if the device were offline.
struct OfflineHTTPClient: HTTPClient {
    func data(for request: URLRequest) async throws -> Data {
        throw URLError(.notConnectedToInternet)
    }
}

/// Serves the recorded High Surf Advisory and high rip current risk from 25 Dec 2026, with
/// that day's beach forecasts replaced by the usual fixtures. Alerts can be made to fail.
struct HazardFixtureClient: HTTPClient {
    var alertsFail = false

    func data(for request: URLRequest) async throws -> Data {
        let name = try FixtureHTTPClient.fixtureName(for: request.url!)
        switch name {
        case "nws-alerts" where alertsFail: throw URLError(.timedOut)
        case "nws-alerts": return try Fixtures.data(named: "nws-alerts-high-surf")
        case "nws-surf-zone": return try Fixtures.data(named: "nws-surf-zone-high")
        default: return try Fixtures.data(named: name)
        }
    }
}

/// Serves fixtures and counts requests.
final class CountingFixtureClient: HTTPClient {
    private let count = Mutex(0)
    var requestCount: Int { count.withLock { $0 } }

    func data(for request: URLRequest) async throws -> Data {
        count.withLock { $0 += 1 }
        return try Fixtures.data(named: FixtureHTTPClient.fixtureName(for: request.url!))
    }
}

final class StubQuakeRepository: QuakeRepository {
    private let result: Mutex<Result<[Quake], URLError>>
    private let calls = Mutex<[RefreshPolicy]>([])

    init(_ quakes: [Quake], fetchedAt: Date = Fixtures.referenceDate) {
        result = Mutex(.success(quakes))
    }

    var policies: [RefreshPolicy] { calls.withLock { $0 } }

    func fail(with code: URLError.Code) { result.withLock { $0 = .failure(URLError(code)) } }

    func quakes(matching query: QuakeQuery, policy: RefreshPolicy) async throws -> Cached<[Quake]> {
        calls.withLock { $0.append(policy) }
        let quakes = try result.withLock { try $0.get() }
        return Cached(value: quakes, fetchedAt: Fixtures.referenceDate, origin: .network)
    }
}

final class RecordingNotifications: NotificationPosting {
    private let granted: Bool
    private let posted = Mutex<[(id: String, link: DeepLink)]>([])
    var postedIDs: [String] { posted.withLock { $0.map(\.id) } }
    var postedLinks: [DeepLink] { posted.withLock { $0.map(\.link) } }

    init(granted: Bool = true) { self.granted = granted }

    func requestAuthorization() async -> Bool { granted }
    func post(identifier: String, title: String, body: String, deepLink: DeepLink) async throws {
        posted.withLock { $0.append((identifier, deepLink)) }
    }

    private let pending = Mutex<[String: Date]>([:])
    var scheduled: [String: Date] { pending.withLock { $0 } }

    func schedule(identifier: String, title: String, body: String, deepLink: DeepLink, at date: Date) async throws {
        pending.withLock { $0[identifier] = date }
    }
    func scheduledIdentifiers() async -> [String] { pending.withLock { Array($0.keys) } }
    func cancelScheduled(_ identifiers: [String]) async {
        pending.withLock { pending in identifiers.forEach { pending[$0] = nil } }
    }
}

final class RecordingScheduler: BackgroundScheduling {
    private let requests = Mutex<[Date]>([])
    var scheduled: [Date] { requests.withLock { $0 } }
    func scheduleAppRefresh(identifier: String, earliestBegin: Date) async throws {
        requests.withLock { $0.append(earliestBegin) }
    }
}

@MainActor
final class FakeLiveActivities: LiveActivityControlling {
    var enabled = true
    private(set) var started: [(beachID: String, low: TideExtreme)] = []
    private(set) var active: Set<String> = []

    func isTrackingLowTide(beachID: String) -> Bool { active.contains(beachID) }

    func startLowTide(beach: Beach, low: TideExtreme) async throws {
        guard enabled else { throw LiveActivityError.disabled }
        started.append((beach.id, low))
        active.insert(beach.id)
    }

    func endLowTide(beachID: String) async { active.remove(beachID) }

    func endFinished(now: Date) async {}
}

struct DeniedLocationProvider: LocationProviding {
    func currentCoordinate() async throws -> Coordinate { throw LocationError.denied }
}

func freshDefaults() -> UserDefaults {
    let name = "coastwatch.tests.\(UUID().uuidString)"
    return UserDefaults(suiteName: name)!
}

@MainActor
func makeFlags(_ values: [FeatureFlag: Bool] = [:], defaults: UserDefaults = freshDefaults()) -> FeatureFlagStore {
    FeatureFlagStore(resolver: FeatureFlagResolver(source: StaticFeatureFlagSource(values), defaults: defaults))
}

/// Quake checks use a stub repository; low-tide checks read the recorded fixtures.
func makeAlertRefresh(quakes: [Quake], quakePreferences: QuakeAlertPreferences, lowTidePreferences: LowTideAlertPreferences,
                      flags: FeatureFlagResolver, notifications: any NotificationPosting,
                      scheduler: any BackgroundScheduling,
                      reminderStore: TidePoolReminderStore = TidePoolReminderStore(defaults: freshDefaults())) -> AlertRefresh {
    let services = Fixtures.services()
    let reminders = TidePoolReminders(store: reminderStore, flags: flags, notifications: notifications, clock: services.clock)
    return AlertRefresh(
        quakes: QuakeAlertChecker(quakes: StubQuakeRepository(quakes), preferences: quakePreferences, flags: flags,
                                  notifications: notifications, clock: services.clock),
        lowTides: LowTideAlertChecker(tides: services.tides, weather: services.weather, preferences: lowTidePreferences,
                                      flags: flags, notifications: notifications, clock: services.clock, reminders: reminders),
        reminders: reminders,
        scheduler: scheduler,
        clock: services.clock
    )
}

func quake(_ id: String, magnitude: Double, hoursAgo: Double, kilometersNorth: Double = 10) -> Quake {
    Quake(
        id: id, magnitude: magnitude, place: "Test \(id)",
        time: Fixtures.referenceDate.addingTimeInterval(-hoursAgo * 3_600),
        coordinate: Coordinate(latitude: Coordinate.sanDiego.latitude + kilometersNorth / 111.2, longitude: Coordinate.sanDiego.longitude),
        depthKilometers: 8, detailURL: nil
    )
}

func pacific(_ text: String) -> Date {
    PacificTime.parseLocalTimestamp(text)!
}
