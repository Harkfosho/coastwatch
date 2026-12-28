import Charts
import CoastwatchCore
import SwiftUI

/// "Right now: Good (72)" plus the best window today and an hour-by-hour score strip.
struct BeachWindowCard: View {
    let currentScore: HourScore?
    let bestWindow: BeachWindow?
    let daylightScores: [HourScore]
    let hasDaylightLeft: Bool
    let now: Date

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Card(title: "Beach score", systemImage: "sun.max") {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
            layout {
                gauge
                summary
            }
            if !daylightScores.isEmpty {
                hourlyStrip
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("beachScoreCard")
    }

    @ViewBuilder
    private var gauge: some View {
        if let currentScore, currentScore.factors.contains(.dark) {
            Image(systemName: "moon.stars.fill")
                .font(.title)
                .foregroundStyle(.indigo)
                .frame(width: 64, height: 64)
                .background(Color.indigo.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
        } else if let currentScore {
            let rating = ScoreRating(currentScore.value)
            Gauge(value: Double(currentScore.value), in: 0...100) {
                Text("Score")
            } currentValueLabel: {
                Text(currentScore.value, format: .number)
                    .font(.title2.bold())
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(rating.color)
            .scaleEffect(dynamicTypeSize.isAccessibilitySize ? 1 : 1.2)
            .padding(4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Score right now"))
            .accessibilityValue(Text("\(currentScore.value) out of 100, \(Text(rating.label))"))
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let currentScore {
                if currentScore.factors.contains(.dark) {
                    Text("It's dark out right now.")
                        .font(.title3.weight(.semibold))
                } else {
                    Text("Right now: \(Text(ScoreRating(currentScore.value).label))")
                        .font(.title3.weight(.semibold))
                }
            }
            if currentScore?.factors.contains(.safetyAlert) == true {
                Label("Limited for safety", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("scoreLimited")
            }
            if let bestWindow {
                Text("Best today: \(Format.timeRange(bestWindow.start, bestWindow.end))")
                    .font(.body.weight(.medium))
                    .accessibilityIdentifier("bestWindow")
                if !bestWindow.highlights.isEmpty {
                    Text(bestWindow.highlights.map { String(localized: $0.label) }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if daylightScores.isEmpty {
                Text("There isn't enough data to score this activity right now.")
                    .font(.body.weight(.medium))
            } else if !hasDaylightLeft {
                Text("No daylight left today. Check back in the morning.")
                    .font(.body.weight(.medium))
                    .accessibilityIdentifier("bestWindow")
            } else {
                Text("No great window left today.")
                    .font(.body.weight(.medium))
                    .accessibilityIdentifier("bestWindow")
                Group {
                    if daylightScores.contains(where: { $0.factors.contains(.safetyAlert) }) {
                        Text("Safety concerns affect this activity today.")
                    } else {
                        Text("Conditions stay outside the good range for this activity.")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var hourlyStrip: some View {
        Chart {
            if let bestWindow {
                RectangleMark(xStart: .value("Start", bestWindow.start), xEnd: .value("End", bestWindow.end))
                    .foregroundStyle(Color.green.opacity(0.15))
            }
            ForEach(daylightScores, id: \.time) { score in
                BarMark(
                    x: .value("Hour", score.time, unit: .hour),
                    y: .value("Score", score.value)
                )
                .foregroundStyle(ScoreRating(score.value).color.gradient)
                .cornerRadius(3)
            }
            RuleMark(x: .value("Now", now))
                .foregroundStyle(.primary.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        }
        .chartYScale(domain: 0...100)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 3, calendar: PacificTime.calendar)) { _ in
                AxisValueLabel(format: Format.chartHour, centered: true)
            }
        }
        .frame(height: 70)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Hourly beach score"))
        .accessibilityValue(Text(hourlySummary))
    }

    private var hourlySummary: String {
        daylightScores
            .map { "\(Format.time($0.time)) \($0.value)" }
            .formatted(.list(type: .and, width: .narrow))
    }
}
