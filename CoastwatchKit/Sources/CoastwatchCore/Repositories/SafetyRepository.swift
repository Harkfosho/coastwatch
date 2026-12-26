import Foundation

public protocol SafetyRepository: Sendable {
    /// Alerts for the San Diego County coast and any others covering a beach, soonest first.
    func alerts(at coordinate: Coordinate, policy: RefreshPolicy) async throws -> Cached<[HazardAlert]>
    /// The surf zone forecast for the San Diego County coast.
    func surfZone(policy: RefreshPolicy) async throws -> Cached<SurfZoneForecast>
}

/// National Weather Service alerts (10 minute cache) and surf zone forecast (1 hour cache).
public struct NWSSafetyRepository: SafetyRepository {
    public static let alertsMaxAge: TimeInterval = 10 * 60
    public static let surfZoneMaxAge: TimeInterval = 60 * 60
    static let alertsURL = "https://api.weather.gov/alerts/active"
    static let surfZoneURL = "https://api.weather.gov/products/types/SRF/locations/SGX/latest"
    /// "San Diego County Coastal Areas".
    static let coastZoneID = "CAZ043"

    private let http: any HTTPClient
    private let loader: CachedLoader

    public init(http: any HTTPClient, loader: CachedLoader) {
        self.http = http
        self.loader = loader
    }

    public func alerts(at coordinate: Coordinate, policy: RefreshPolicy) async throws -> Cached<[HazardAlert]> {
        // Both are needed. NWS puts many shoreline points in the ocean's zone, so asking by point
        // alone misses advisories issued for the coast; asking by zone alone misses warnings drawn
        // around a single storm. If either fails, so does the check.
        let point = String(format: "%.4f,%.4f", coordinate.latitude, coordinate.longitude)
        async let coast = alerts(matching: "zone", Self.coastZoneID, policy: policy)
        async let local = alerts(matching: "point", point, policy: policy)
        let results = try await [coast, local]

        var ids: Set<String> = []
        return Cached(
            value: results.flatMap(\.value)
                .filter { ids.insert($0.id).inserted }
                .sorted { ($0.start, $0.id) < ($1.start, $1.id) },
            fetchedAt: results.map(\.fetchedAt).min() ?? .distantPast,
            origin: results.map(\.origin).first { $0 == .staleCache } ?? results[0].origin
        )
    }

    private func alerts(matching filter: String, _ value: String, policy: RefreshPolicy) async throws -> Cached<[HazardAlert]> {
        let http = self.http
        return try await loader.load(key: "nws.alerts.\(value)", maxAge: Self.alertsMaxAge, policy: policy) {
            let url = try URLComponents.url(Self.alertsURL, [filter: value])
            return try Self.decodeAlerts(try await http.data(for: .get(url)))
        }
    }

    public func surfZone(policy: RefreshPolicy) async throws -> Cached<SurfZoneForecast> {
        let http = self.http
        return try await loader.load(key: "nws.surfzone", maxAge: Self.surfZoneMaxAge, policy: policy) {
            guard let url = URL(string: Self.surfZoneURL) else { throw HTTPError.invalidResponse }
            return try Self.decodeSurfZone(try await http.data(for: .get(url)))
        }
    }

    static func decodeAlerts(_ data: Data) throws -> [HazardAlert] {
        struct Response: Decodable {
            struct Feature: Decodable { let properties: Properties }
            struct Properties: Decodable {
                let id: String
                let event: String
                let status: String
                let severity: String?
                let effective: String
                let onset: String?
                let expires: String
                let ends: String?
                let description: String?
                let instruction: String?
            }
            let features: [Feature]
        }
        return try JSONDecoder().decode(Response.self, from: data).features
            .map(\.properties)
            // NWS also publishes tests and exercises through this feed.
            .filter { $0.status == "Actual" }
            .map { alert in
                HazardAlert(
                    id: alert.id,
                    event: alert.event,
                    severity: alert.severity ?? "Unknown",
                    start: try date(alert.onset ?? alert.effective),
                    // `expires` is when the message lapses, which can be long before the hazard ends.
                    end: try date(alert.ends ?? alert.expires),
                    details: unwrapped(alert.description ?? ""),
                    instruction: alert.instruction.map(unwrapped)
                )
            }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    static func decodeSurfZone(_ data: Data) throws -> SurfZoneForecast {
        struct Response: Decodable {
            let issuanceTime: String
            let productText: String
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let issuedAt = try date(response.issuanceTime)
        let periods = SurfZoneTextParser.periods(in: response.productText, zone: coastZoneID, issuedAt: issuedAt)
        guard !periods.isEmpty else {
            // An unreadable forecast must surface as an error, not as "no risk".
            throw corrupted("No rip current risk for \(coastZoneID) in the surf zone forecast")
        }
        return SurfZoneForecast(issuedAt: issuedAt, periods: periods)
    }

    /// Joins NWS's hard-wrapped lines, keeping the blank lines between paragraphs.
    static func unwrapped(_ text: String) -> String {
        text.components(separatedBy: "\n\n")
            .map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }
            .joined(separator: "\n\n")
    }

    private static func date(_ text: String) throws -> Date {
        guard let date = ISO8601DateFormatter().date(from: text) else { throw corrupted("Bad NWS time \(text)") }
        return date
    }

    private static func corrupted(_ message: String) -> DecodingError {
        .dataCorrupted(.init(codingPath: [], debugDescription: message))
    }
}

/// Reads rip current risk out of the plain-text Surf Zone Forecast:
///
///     CAZ043-261015-
///     San Diego County Coastal Areas-
///     .THIS AFTERNOON THROUGH SATURDAY...
///     Rip Current Risk*.............High.
///     .SUNDAY...
///     Rip Current Risk*.............Moderate.
///     $$
enum SurfZoneTextParser {
    static func periods(in text: String, zone: String, issuedAt: Date) -> [SurfZoneForecast.Period] {
        let sections = text.components(separatedBy: "$$")
        guard let section = sections.first(where: { covers($0, zone: zone) }) else { return [] }

        let calendar = PacificTime.calendar
        var nextDay = calendar.startOfDay(for: issuedAt)
        var days: (first: Date, last: Date)?
        var periods: [SurfZoneForecast.Period] = []

        for rawLine in section.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let label = periodLabel(line) {
                let range = dayRange(for: label, startingFrom: nextDay, isFirst: days == nil)
                days = range
                nextDay = calendar.date(byAdding: .day, value: 1, to: range.last) ?? range.last
            } else if let days, let risk = ripCurrentRisk(line) {
                periods.append(.init(firstDay: days.first, lastDay: days.last, ripCurrentRisk: risk))
            }
        }
        return periods
    }

    /// Zone lines look like "CAZ043-261015-", or "CAZ043-552-261015-" when zones share a forecast.
    private static func covers(_ section: String, zone: String) -> Bool {
        let prefix = String(zone.prefix(3))
        let number = String(zone.suffix(3))
        return section.split(whereSeparator: \.isNewline).contains { line in
            line.hasPrefix(prefix) && line.dropFirst(3).split(separator: "-").contains { $0 == number }
        }
    }

    /// ".SUNDAY..." but not "...HIGH SURF ADVISORY...".
    private static func periodLabel(_ line: String) -> String? {
        guard line.hasPrefix("."), !line.hasPrefix(".."), line.hasSuffix("...") else { return nil }
        return String(line.dropFirst().dropLast(3)).uppercased()
    }

    /// "Moderate to High" counts as high.
    private static func ripCurrentRisk(_ line: String) -> RipCurrentRisk? {
        let text = line.lowercased()
        guard text.hasPrefix("rip current risk"), text.contains("..") else { return nil }
        if text.contains("high") { return .high }
        if text.contains("moderate") { return .moderate }
        if text.contains("low") { return .low }
        return nil
    }

    /// Labels without a weekday ("TODAY", "TONIGHT", "CHRISTMAS DAY") cover the next uncovered day.
    private static func dayRange(for label: String, startingFrom day: Date, isFirst: Bool) -> (first: Date, last: Date) {
        let names = ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]
        let words = label.split(whereSeparator: { !$0.isLetter }).map(String.init)
        let weekdays = words.compactMap { word in names.firstIndex(of: word).map { $0 + 1 } }
        guard let firstWeekday = weekdays.first, let lastWeekday = weekdays.last else { return (day, day) }

        // "THIS AFTERNOON THROUGH SATURDAY" starts on the day it was issued.
        let startsWithWeekday = words.first.map(names.contains) ?? false
        let first = startsWithWeekday || !isFirst ? next(firstWeekday, from: day) : day
        return (first, next(lastWeekday, from: first))
    }

    /// The first day on or after `day` that falls on `weekday`.
    private static func next(_ weekday: Int, from day: Date) -> Date {
        let calendar = PacificTime.calendar
        let offset = (weekday - calendar.component(.weekday, from: day) + 7) % 7
        return calendar.date(byAdding: .day, value: offset, to: day) ?? day
    }
}
