import CoastwatchCore
import SwiftUI

struct ConditionsCard: View {
    let conditions: HourlyConditions?
    let sunTimes: SunTimes?
    let isUnavailable: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Card(title: "Conditions now", systemImage: "thermometer.and.liquid.waves") {
            if isUnavailable {
                Label("Wave and weather data are unavailable right now.", systemImage: "wifi.slash")
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    tile("Water", "drop", conditions?.waterTemperatureCelsius.map(Format.temperature))
                    tile("Air", "thermometer.medium", conditions?.airTemperatureCelsius.map(Format.temperature))
                    tile("Waves", "water.waves", conditions?.waveHeightMeters.map(Format.height),
                         detail: conditions?.wavePeriodSeconds.map { String(localized: "every \(Format.seconds($0))") })
                    swellTile
                    tile("Wind", "wind", conditions?.windSpeedKph.map(Format.windSpeed))
                    tile("UV index", "sun.max.trianglebadge.exclamationmark", conditions?.uvIndex.map(Format.uvIndex),
                         detail: conditions?.uvIndex.map { String(localized: UVLevel($0).label) })
                    tile("Sunrise", "sunrise", sunTimes.map { Format.time($0.sunrise) })
                    tile("Sunset", "sunset", sunTimes.map { Format.time($0.sunset) })
                }
            }
        }
    }

    /// Swell height and period, plus where it comes from. Falls back to the combined wave
    /// direction when the forecast has no swell data.
    private var swellTile: some View {
        let height = conditions?.swellHeightMeters ?? conditions?.waveHeightMeters
        let period = conditions?.swellPeriodSeconds ?? conditions?.wavePeriodSeconds
        let point = (conditions?.swellDirectionDegrees ?? conditions?.waveDirectionDegrees).flatMap(CompassPoint.init(degrees:))
        let value: String? = height.map { height in
            guard let period else { return Format.height(height) }
            return String(localized: "\(Format.height(height)) at \(Format.seconds(period))")
        }
        return VStack(alignment: .leading, spacing: 2) {
            Label { Text("Swell") } icon: { Image(systemName: "water.waves.and.arrow.trianglehead.up") }
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value ?? "—")
                .font(.title3.weight(.semibold))
            if let point {
                HStack(spacing: 4) {
                    // The arrow points where the swell travels: away from its source.
                    Image(systemName: "location.north.fill")
                        .rotationEffect(.degrees(point.degrees + 180))
                        .accessibilityHidden(true)
                    Text("from \(String(localized: point.abbreviation))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(swellAccessibilityLabel(value: value, point: point))
    }

    private func swellAccessibilityLabel(value: String?, point: CompassPoint?) -> Text {
        guard let value else { return Text("Swell unavailable") }
        guard let point else { return Text("Swell \(value)") }
        return Text("Swell \(value), from the \(String(localized: point.spokenName))")
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    private func tile(_ title: LocalizedStringResource, _ symbol: String, _ value: String?, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label { Text(title) } icon: { Image(systemName: symbol) }
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value ?? "—")
                .font(.title3.weight(.semibold))
                .accessibilityLabel(value.map { Text($0) } ?? Text("Unavailable"))
            if let detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
