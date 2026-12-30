import Foundation

/// Sunrise and sunset from the standard sunrise equation, accurate to a couple of minutes in San Diego.
/// The weather forecast has sun times for eight days only; this covers any date without a request.
public enum SolarCalculator {
    /// Sun times on the Pacific day containing `date`, or nil where the sun doesn't rise or set that day.
    public static func sunTimes(onDayContaining date: Date, at coordinate: Coordinate) -> SunTimes? {
        let day = PacificTime.calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        guard let noon = utc.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) else { return nil }

        // Days since the J2000 epoch, at mean solar noon for this longitude.
        let solarNoon = (noon.timeIntervalSince1970 - j2000) / 86_400 - coordinate.longitude / 360
        let anomaly = radians(357.5291 + 0.98560028 * solarNoon)
        let center = 1.9148 * sin(anomaly) + 0.02 * sin(2 * anomaly) + 0.0003 * sin(3 * anomaly)
        let longitude = anomaly + radians(center + 180 + 102.9372)
        let transit = solarNoon + 0.0053 * sin(anomaly) - 0.0069 * sin(2 * longitude)

        let declination = asin(sin(longitude) * sin(radians(23.4397)))
        let latitude = radians(coordinate.latitude)
        // −0.833° allows for refraction and the size of the sun's disc.
        let cosHourAngle = (sin(radians(-0.833)) - sin(latitude) * sin(declination)) / (cos(latitude) * cos(declination))
        guard (-1...1).contains(cosHourAngle) else { return nil }
        let halfDay = acos(cosHourAngle) / (2 * .pi)
        return SunTimes(sunrise: instant(transit - halfDay), sunset: instant(transit + halfDay))
    }

    /// Noon UTC on 1 January 2000, in Unix time.
    private static let j2000: TimeInterval = 946_728_000

    private static func instant(_ days: Double) -> Date {
        Date(timeIntervalSince1970: j2000 + days * 86_400)
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
}
