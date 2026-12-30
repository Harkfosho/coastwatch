import CoastwatchCore
import Foundation

/// Serves API responses recorded on 6 Dec 2026, so tests, previews and UI tests never hit the network.
/// Days after 7 Dec, and the chance of rain, were fetched on 26 Dec 2026 for the same dates.
/// `noaa-hilo-90-days` was fetched that day too, for 6 Dec 2026 to 5 Mar 2027.
/// The two National Weather Service responses for that day are hand-written in the recorded format;
/// `nws-alerts-high-surf` and `nws-surf-zone-high` are real, recorded on 25 Dec 2026 during a High Surf Advisory.
public struct FixtureHTTPClient: HTTPClient {
    public enum FixtureError: Error, Equatable {
        case noFixture(String)
        case missingResource(String)
    }

    /// Requests served so far, for assertions about what was fetched.
    public let log: RequestLog

    public init(log: RequestLog = RequestLog()) {
        self.log = log
    }

    public func data(for request: URLRequest) async throws -> Data {
        guard let url = request.url else { throw FixtureError.noFixture("nil URL") }
        await log.record(url)
        let name = try Self.fixtureName(for: url)
        return try Fixtures.data(named: name)
    }

    public static func fixtureName(for url: URL) throws -> String {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch url.host() {
        case "api.tidesandcurrents.noaa.gov":
            guard query.first(where: { $0.name == "interval" })?.value == "hilo" else { return "noaa-hourly" }
            return dayCount(query) > 8 ? "noaa-hilo-90-days" : "noaa-hilo"
        case "marine-api.open-meteo.com":
            return "open-meteo-marine"
        case "api.open-meteo.com":
            return "open-meteo-forecast"
        case "api.weather.gov":
            return url.path().contains("/alerts/") ? "nws-alerts" : "nws-surf-zone"
        case "earthquake.usgs.gov":
            return "usgs-quakes"
        default:
            throw FixtureError.noFixture(url.absoluteString)
        }
    }

    /// Days in a NOAA request, counting both ends.
    private static func dayCount(_ query: [URLQueryItem]) -> Int {
        let dates = ["begin_date", "end_date"].compactMap { name in
            query.first { $0.name == name }?.value.flatMap { try? Date($0, strategy: dayStamp) }
        }
        guard dates.count == 2 else { return 0 }
        return Int((dates[1].timeIntervalSince(dates[0]) / 86_400).rounded()) + 1
    }

    private static let dayStamp = Date.ParseStrategy(
        format: "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)", timeZone: .gmt)
}

public actor RequestLog {
    public private(set) var urls: [URL] = []
    public init() {}
    func record(_ url: URL) { urls.append(url) }
}

public enum Fixtures {
    /// Noon Pacific on the day the fixtures were recorded. UI-test runs freeze the clock here.
    public static let referenceDate: Date = {
        PacificTime.parseLocalTimestamp("2026-12-06 12:00") ?? Date(timeIntervalSince1970: 1_796_587_200)
    }()

    public static func data(named name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw FixtureHTTPClient.FixtureError.missingResource(name)
        }
        return try Data(contentsOf: url)
    }

    /// A fully wired service graph backed by fixtures and an in-memory cache.
    public static func services(clock: any DateProviding = FixedDateProvider(referenceDate)) -> CoastwatchServices {
        CoastwatchServices(http: FixtureHTTPClient(), cache: InMemoryCacheStore(), clock: clock)
    }
}
