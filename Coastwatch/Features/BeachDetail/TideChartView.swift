import Accessibility
import Charts
import CoastwatchCore
import SwiftUI

struct TideCard: View {
    @Bindable var viewModel: BeachDetailViewModel

    var body: some View {
        Card(title: "Tides", systemImage: "water.waves") {
            if let failure = viewModel.tideFailure {
                Label { Text(failure.title) } icon: { Image(systemName: failure.symbolName) }
                    .foregroundStyle(.secondary)
            } else {
                if let next = viewModel.nextExtreme {
                    HStack {
                        Image(systemName: next.kind.symbolName)
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Text("Next: \(Text(next.kind.label)) at \(Format.time(next.time)), \(Format.height(next.heightMeters))")
                            .font(.subheadline.weight(.medium))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("nextTide")
                }
                TideChartView(
                    points: viewModel.todaysTidePoints,
                    extremes: viewModel.todaysExtremes,
                    sunTimes: viewModel.report?.sunTimes,
                    bestWindow: viewModel.bestWindow,
                    now: viewModel.now,
                    selectedTime: $viewModel.selectedTime,
                    selectedHeight: viewModel.selectedHeight
                )
                extremesList
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var extremesList: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: 8) { extremeChips }
    }

    @ViewBuilder
    private var extremeChips: some View {
        ForEach(viewModel.todaysExtremes, id: \.time) { extreme in
            VStack(alignment: .leading, spacing: 2) {
                Text(extreme.kind.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Text(Format.time(extreme.time))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    Text(Format.height(extreme.heightMeters))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
            .opacity(extreme.time < viewModel.now ? 0.6 : 1)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Today's tide curve: night shaded, best window highlighted, a "now" line, labelled highs
/// and lows, and drag-to-scrub. VoiceOver users get an Audio Graph via the chart descriptor.
struct TideChartView: View {
    let points: [TidePoint]
    let extremes: [TideExtreme]
    let sunTimes: SunTimes?
    let bestWindow: BeachWindow?
    let now: Date
    @Binding var selectedTime: Date?
    let selectedHeight: Double?

    private var dayStart: Date { PacificTime.calendar.startOfDay(for: now) }

    /// Fit the curve with room above and below for the high/low labels.
    private var heightDomain: ClosedRange<Double> {
        let heights = points.map { Format.displayHeight($0.heightMeters) }
        guard let low = heights.min(), let high = heights.max() else { return 0...1 }
        let padding = max((high - low) * 0.25, 0.3)
        return (low - padding)...(high + padding)
    }
    private var dayEnd: Date { PacificTime.calendar.date(byAdding: .day, value: 1, to: dayStart) ?? now }

    var body: some View {
        Chart {
            if let sunTimes {
                RectangleMark(xStart: .value("Night", dayStart), xEnd: .value("Sunrise", sunTimes.sunrise))
                    .foregroundStyle(Color.indigo.opacity(0.12))
                RectangleMark(xStart: .value("Sunset", sunTimes.sunset), xEnd: .value("Night", dayEnd))
                    .foregroundStyle(Color.indigo.opacity(0.12))
            }
            if let bestWindow {
                RectangleMark(xStart: .value("Best start", bestWindow.start), xEnd: .value("Best end", bestWindow.end))
                    .foregroundStyle(Color.green.opacity(0.18))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text("Best")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                    }
            }
            ForEach(points, id: \.time) { point in
                AreaMark(x: .value("Time", point.time), y: .value("Height", Format.displayHeight(point.heightMeters)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(colors: [.accentColor.opacity(0.35), .accentColor.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", point.time), y: .value("Height", Format.displayHeight(point.heightMeters)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            ForEach(extremes, id: \.time) { extreme in
                PointMark(x: .value("Time", extreme.time), y: .value("Height", Format.displayHeight(extreme.heightMeters)))
                    .foregroundStyle(Color.accentColor)
                    .annotation(position: extreme.kind == .high ? .top : .bottom, spacing: 4) {
                        Text(Format.time(extreme.time))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
            RuleMark(x: .value("Now", now))
                .foregroundStyle(Color.orange)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            if let selectedTime, let selectedHeight {
                RuleMark(x: .value("Selected", selectedTime))
                    .foregroundStyle(Color.primary.opacity(0.4))
                    .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(Format.time(selectedTime)).font(.caption.weight(.semibold))
                            Text(Format.height(selectedHeight)).font(.caption)
                        }
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
            }
        }
        .chartXScale(domain: dayStart...dayEnd)
        .chartYScale(domain: heightDomain)
        .chartXSelection(value: $selectedTime)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6, calendar: PacificTime.calendar)) { _ in
                AxisGridLine()
                AxisValueLabel(format: Format.chartHour)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let height = value.as(Double.self) {
                        Text(height.formatted(.number.precision(.fractionLength(0))) + " " + Format.lengthUnit.symbol)
                    }
                }
            }
        }
        .frame(height: 220)
        .padding(.top, 8)
        .accessibilityLabel(Text("Tide height today"))
        .accessibilityChartDescriptor(TideChartDescriptor(points: points, extremes: extremes))
        .accessibilityIdentifier("tideChart")
    }
}

/// Feeds VoiceOver's Audio Graph: users can hear the tide curve rise and fall.
struct TideChartDescriptor: AXChartDescriptorRepresentable {
    let points: [TidePoint]
    let extremes: [TideExtreme]

    func makeChartDescriptor() -> AXChartDescriptor {
        let start = points.first?.time ?? .now
        let hours = points.map { $0.time.timeIntervalSince(start) / 3_600 }
        let heights = points.map { Format.displayHeight($0.heightMeters) }
        let unit = Format.lengthUnit.symbol

        let xAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Time"),
            range: 0...max(hours.max() ?? 1, 1),
            gridlinePositions: []
        ) { hour in Format.time(start.addingTimeInterval(hour * 3_600)) }

        let yAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Tide height"),
            range: (heights.min() ?? 0)...max(heights.max() ?? 1, (heights.min() ?? 0) + 0.1),
            gridlinePositions: []
        ) { height in "\(height.formatted(.number.precision(.fractionLength(1)))) \(unit)" }

        let series = AXDataSeriesDescriptor(
            name: String(localized: "Tide"),
            isContinuous: true,
            dataPoints: zip(hours, heights).map { AXDataPoint(x: $0, y: $1) }
        )

        let summary = extremes
            .map { "\(String(localized: $0.kind.label)) \(Format.time($0.time)), \(Format.height($0.heightMeters))" }
            .formatted(.list(type: .and))

        return AXChartDescriptor(
            title: String(localized: "Tide height today"),
            summary: summary,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: [series]
        )
    }
}
