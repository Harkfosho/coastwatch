import CoastwatchCore
import SwiftUI

/// "Next 7 days": the best time each day for the chosen activity, with the forecast behind it.
struct WeekOutlookCard: View {
    let days: [DayOutlook]
    /// Marked in the list. Nil when no day has a good window.
    let bestDay: DayOutlook?
    let showsSafety: Bool
    let alertsAreUnverified: Bool

    /// Below this, a chance of rain isn't worth the space.
    nonisolated static let shownRainChance = 20.0

    var body: some View {
        Card(title: "Next 7 days", systemImage: "calendar") {
            if days.allSatisfy({ $0.score == nil }) {
                Label("There isn't enough data to score the coming days.", systemImage: "wifi.slash")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(days) { day in
                    if day.id != days.first?.id { Divider() }
                    DayRow(day: day, isBest: day.id == bestDay?.id)
                }
            }
            footnotes
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekOutlook")
    }

    private var footnotes: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsSafety && alertsAreUnverified {
                Label("Couldn't check for current alerts.", systemImage: "wifi.slash")
                    .foregroundStyle(.orange)
            }
            if days.contains(where: \.mayHaveRunoff) {
                Text("Rain washes bacteria into the ocean. San Diego County advises staying out of the water for 3 days after it.")
                    .accessibilityIdentifier("rainAdvice")
            }
            Text("Later days are less certain.")
            if showsSafety {
                Text("Rip current risk is only forecast a day or two ahead, and new alerts can be issued at any time.")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

private struct DayRow: View {
    let day: DayOutlook
    let isBest: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.weekdayAndDate(day.day))
                    .font(.headline)
                if isBest {
                    Label("Best day", systemImage: "star.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.green)
                }
                Text(timing)
                    .font(.subheadline)
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(day.alerts) { warning(Text($0.title)) }
                if day.ripCurrentRisk == .high { warning(Text("High rip current risk")) }
                if day.mayHaveRunoff { warning(Text("Possible rain runoff")) }
            }
            if !isStacked { Spacer(minLength: 8) }
            if let score = day.score { scoreLabel(score, isStacked: isStacked) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("outlook.\(PacificTime.dayStamp(day.day))")
    }

    private var timing: String {
        if let window = day.bestWindow { return Format.timeRange(window.start, window.end) }
        if day.score == nil { return String(localized: "Not enough data") }
        return day.isLimitedBySafety
            ? String(localized: "Not recommended for safety")
            : String(localized: "No good window")
    }

    private var details: [String] {
        var details: [String] = []
        if let waves = day.waveHeightMeters {
            details.append(String(localized: "Waves \(Format.heightRange(waves))"))
        }
        if let high = day.highTemperatureCelsius {
            details.append(String(localized: "High \(Format.temperature(high))"))
        }
        if let rain = day.rainChancePercent, rain >= WeekOutlookCard.shownRainChance {
            details.append(String(localized: "Rain \(Format.percent(rain))"))
        }
        return details
    }

    private func warning(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "exclamationmark.triangle.fill") }
            .font(.subheadline)
            .foregroundStyle(.orange)
    }

    private func scoreLabel(_ score: Int, isStacked: Bool) -> some View {
        let rating = ScoreRating(score)
        return VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
            Text(score, format: .number)
                .font(.title2.bold())
            Text(rating.label)
                .font(.caption)
        }
        .foregroundStyle(rating.color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(score) out of 100, \(Text(rating.label))"))
    }
}
