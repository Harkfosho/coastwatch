import Foundation

/// All beaches are in San Diego, so every API is queried and parsed in Pacific time.
public enum PacificTime {
    public static let timeZone: TimeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current

    /// Days to request from every forecast source: today plus the seven in the outlook.
    static let forecastDays = 8

    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// `yyyyMMdd`, the date format NOAA expects.
    public static func dayStamp(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Parses local wall-clock timestamps such as `2026-12-06 14:04` (NOAA)
    /// or `2026-12-06T14:00` (Open-Meteo) into absolute dates.
    public static func parseLocalTimestamp(_ text: String) -> Date? {
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count >= 3 else { return nil }
        let components = DateComponents(
            year: numbers[0], month: numbers[1], day: numbers[2],
            hour: numbers.count > 3 ? numbers[3] : 0,
            minute: numbers.count > 4 ? numbers[4] : 0
        )
        return calendar.date(from: components)
    }

    /// The start of every hour in the Pacific day containing `date` (23–25 entries across DST changes).
    public static func hours(ofDayContaining date: Date) -> [Date] {
        let calendar = calendar
        guard let interval = calendar.dateInterval(of: .day, for: date) else { return [] }
        var hours: [Date] = []
        var cursor = interval.start
        while cursor < interval.end {
            hours.append(cursor)
            guard let next = calendar.date(byAdding: .hour, value: 1, to: cursor) else { break }
            cursor = next
        }
        return hours
    }
}
