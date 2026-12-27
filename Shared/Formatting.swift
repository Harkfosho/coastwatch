import CoastwatchCore
import Foundation
import SwiftUI

/// Locale-aware formatting shared by the app and the widget. Times are always shown in
/// Pacific time because that is where the beaches are, whatever the device's time zone.
enum Format {
    /// Feet in the US, metres elsewhere.
    static var lengthUnit: UnitLength {
        Locale.current.measurementSystem == .us ? .feet : .meters
    }

    static func displayHeight(_ meters: Double) -> Double {
        Measurement(value: meters, unit: UnitLength.meters).converted(to: lengthUnit).value
    }

    static func height(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .converted(to: lengthUnit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    /// "2.9–3.6 ft", or one height when both ends round to the same number.
    static func heightRange(_ meters: ClosedRange<Double>) -> String {
        let low = displayHeight(meters.lowerBound).formatted(.number.precision(.fractionLength(1)))
        let high = displayHeight(meters.upperBound).formatted(.number.precision(.fractionLength(1)))
        return low == high ? height(meters.upperBound) : "\(low)–\(height(meters.upperBound))"
    }

    /// "40%" for 40.
    static func percent(_ value: Double) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func windSpeed(_ kph: Double) -> String {
        let unit: UnitSpeed = Locale.current.measurementSystem == .metric ? .kilometersPerHour : .milesPerHour
        return Measurement(value: kph, unit: UnitSpeed.kilometersPerHour)
            .converted(to: unit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func distance(kilometers: Double) -> String {
        let unit: UnitLength = Locale.current.measurementSystem == .metric ? .kilometers : .miles
        return Measurement(value: kilometers, unit: UnitLength.kilometers)
            .converted(to: unit)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func seconds(_ value: Double) -> String {
        Measurement(value: value, unit: UnitDuration.seconds)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func time(_ date: Date) -> String {
        date.formatted(timeStyle)
    }

    /// Hour-only chart axis label, for example "2 PM".
    ///
    /// `AxisValueLabel(format:)` uses the format style's time zone and ignores the SwiftUI
    /// environment, so an unpinned style follows the device and drifts away from the Pacific
    /// times printed beside the chart.
    static var chartHour: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.hour()
        style.timeZone = PacificTime.timeZone
        return style
    }

    static func timeRange(_ start: Date, _ end: Date) -> String {
        "\(time(start))–\(time(end))"
    }

    static func dayAndTime(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.timeZone = PacificTime.timeZone
        return date.formatted(style)
    }

    /// "Mon, Dec 7"
    static func weekdayAndDate(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = PacificTime.timeZone
        return date.formatted(style)
    }

    /// "January 2027"
    static func month(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.timeZone = PacificTime.timeZone
        return date.formatted(style)
    }

    /// "2 hr. ago", measured from the injected clock rather than the wall clock.
    static func relative(_ date: Date, to now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// "WSW" for a bearing the swell comes from.
    static func compass(_ degrees: Double) -> String? {
        CompassPoint(degrees: degrees).map { String(localized: $0.abbreviation) }
    }

    static func uvIndex(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    static func magnitude(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    private static var timeStyle: Date.FormatStyle {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = PacificTime.timeZone
        return style
    }
}

/// A plain-language band for a 0–100 beach score.
enum ScoreRating {
    case great, good, fair, poor

    init(_ score: Int) {
        switch score {
        case 80...: self = .great
        case 60..<80: self = .good
        case 40..<60: self = .fair
        default: self = .poor
        }
    }

    var label: LocalizedStringResource {
        switch self {
        case .great: "Great"
        case .good: "Good"
        case .fair: "Fair"
        case .poor: "Poor"
        }
    }

    var color: Color {
        switch self {
        case .great: .green
        case .good: .teal
        case .fair: .orange
        case .poor: .red
        }
    }
}

extension ScoreFactor {
    var label: LocalizedStringResource {
        switch self {
        case .lowTide: "Low tide"
        case .calmWaves: "Calm waves"
        case .lightWind: "Light wind"
        case .highTide: "High tide"
        case .bigWaves: "Big waves"
        case .strongWind: "Strong wind"
        case .dark: "After dark"
        case .goodSurf: "Good surf"
        case .longPeriod: "Long-period swell"
        case .warmWater: "Warm water"
        case .smallSurf: "Small surf"
        case .coldWater: "Cold water"
        case .highUV: "High UV"
        case .safetyAlert: "Safety alert"
        }
    }
}

extension BeachActivity {
    var label: LocalizedStringResource {
        switch self {
        case .walk: "Walk"
        case .swim: "Swim"
        case .surf: "Surf"
        case .tidePools: "Tide pools"
        case .family: "Family"
        }
    }

    var symbolName: String {
        switch self {
        case .walk: "figure.walk"
        case .swim: "figure.pool.swim"
        case .surf: "figure.surfing"
        case .tidePools: "fish"
        case .family: "figure.and.child.holdinghands"
        }
    }
}

extension RipCurrentRisk {
    var label: LocalizedStringResource {
        switch self {
        case .low: "Low"
        case .moderate: "Moderate"
        case .high: "High"
        }
    }

    var color: Color {
        switch self {
        case .low: .green
        case .moderate: .orange
        case .high: .red
        }
    }
}

/// The World Health Organization's bands for the UV index.
enum UVLevel {
    case low, moderate, high, veryHigh, extreme

    init(_ index: Double) {
        switch index.rounded() {
        case 11...: self = .extreme
        case 8..<11: self = .veryHigh
        case 6..<8: self = .high
        case 3..<6: self = .moderate
        default: self = .low
        }
    }

    var label: LocalizedStringResource {
        switch self {
        case .low: "Low"
        case .moderate: "Moderate"
        case .high: "High"
        case .veryHigh: "Very high"
        case .extreme: "Extreme"
        }
    }
}

extension HazardAlert {
    /// Translated for the alerts beaches see most; anything else keeps the official English name.
    var title: LocalizedStringResource {
        switch event {
        case "High Surf Advisory": "High Surf Advisory"
        case "High Surf Warning": "High Surf Warning"
        case "Rip Current Statement": "Rip Current Statement"
        case "Beach Hazards Statement": "Beach Hazards Statement"
        case "Coastal Flood Advisory": "Coastal Flood Advisory"
        case "Coastal Flood Warning": "Coastal Flood Warning"
        case "Tsunami Warning": "Tsunami Warning"
        case "Tsunami Advisory": "Tsunami Advisory"
        case "Tsunami Watch": "Tsunami Watch"
        default: "\(event)"
        }
    }
}

extension TideExtreme.Kind {
    var label: LocalizedStringResource {
        switch self {
        case .high: "High tide"
        case .low: "Low tide"
        }
    }

    var symbolName: String {
        switch self {
        case .high: "arrow.up.to.line"
        case .low: "arrow.down.to.line"
        }
    }
}

extension CompassPoint {
    var abbreviation: LocalizedStringResource {
        switch self {
        case .n: "N"
        case .nne: "NNE"
        case .ne: "NE"
        case .ene: "ENE"
        case .e: "E"
        case .ese: "ESE"
        case .se: "SE"
        case .sse: "SSE"
        case .s: "S"
        case .ssw: "SSW"
        case .sw: "SW"
        case .wsw: "WSW"
        case .w: "W"
        case .wnw: "WNW"
        case .nw: "NW"
        case .nnw: "NNW"
        }
    }

    /// Spoken by VoiceOver instead of the abbreviation.
    var spokenName: LocalizedStringResource {
        switch self {
        case .n: "north"
        case .nne: "north-northeast"
        case .ne: "northeast"
        case .ene: "east-northeast"
        case .e: "east"
        case .ese: "east-southeast"
        case .se: "southeast"
        case .sse: "south-southeast"
        case .s: "south"
        case .ssw: "south-southwest"
        case .sw: "southwest"
        case .wsw: "west-southwest"
        case .w: "west"
        case .wnw: "west-northwest"
        case .nw: "northwest"
        case .nnw: "north-northwest"
        }
    }
}
