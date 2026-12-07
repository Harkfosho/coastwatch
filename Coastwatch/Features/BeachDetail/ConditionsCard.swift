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
                    tile("Wind", "wind", conditions?.windSpeedKph.map(Format.windSpeed))
                    tile("Sunrise", "sunrise", sunTimes.map { Format.time($0.sunrise) })
                    tile("Sunset", "sunset", sunTimes.map { Format.time($0.sunset) })
                }
            }
        }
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
