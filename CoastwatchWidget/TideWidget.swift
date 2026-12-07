import AppIntents
import Charts
import CoastwatchCore
import SwiftUI
import WidgetKit

@main
struct CoastwatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        TideWidget()
    }
}

struct SelectBeachIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Beach"
    static let description = IntentDescription("Pick which beach the widget shows.")

    @Parameter(title: "Beach")
    var beach: BeachEntity?

    init() {}
}

struct TideEntry: TimelineEntry {
    let date: Date
    let beach: Beach
    let tides: TideForecast?
    let score: HourScore?
    let bestWindow: BeachWindow?

    var nextExtreme: TideExtreme? { tides?.nextExtreme(after: date) }
    var todaysPoints: [TidePoint] { tides?.points(onDayContaining: date) ?? [] }

    static func placeholder(at date: Date) -> TideEntry {
        TideEntry(date: date, beach: BeachCatalog.defaultBeach, tides: nil, score: nil, bestWindow: nil)
    }
}

struct TideTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TideEntry {
        .placeholder(at: .now)
    }

    func snapshot(for configuration: SelectBeachIntent, in context: Context) async -> TideEntry {
        await entries(for: configuration).first ?? .placeholder(at: .now)
    }

    func timeline(for configuration: SelectBeachIntent, in context: Context) async -> Timeline<TideEntry> {
        let entries = await entries(for: configuration)
        // Refresh hourly so forecasts stay current; entries in between keep the "next tide" accurate.
        let refresh = Date.now.addingTimeInterval(60 * 60)
        return Timeline(entries: entries, policy: .after(refresh))
    }

    /// One entry now and one at the start of each of the next few hours, from a single report.
    private func entries(for configuration: SelectBeachIntent) async -> [TideEntry] {
        let beach = configuration.beach?.beach ?? FavoritesStore.preferredBeach(in: AppGroup.userDefaults)
        let services = CoastwatchServices.live()
        let report = await services.forecast.report(for: beach)
        let showsScore = FeatureFlagResolver.shared.isEnabled(.beachWindowScore)
        let tides = try? report.tides.get().value
        let scorer = BeachWindowScorer()

        let now = services.clock.now()
        let calendar = PacificTime.calendar
        let nextHour = calendar.dateInterval(of: .hour, for: now)?.end ?? now
        let dates = [now] + (0..<6).compactMap { calendar.date(byAdding: .hour, value: $0, to: nextHour) }

        return dates.map { date in
            TideEntry(
                date: date,
                beach: beach,
                tides: tides,
                score: showsScore ? report.score(at: date) : nil,
                bestWindow: showsScore ? scorer.bestWindow(in: report.scores, notBefore: date) : nil
            )
        }
    }
}

struct TideWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TideWidget", intent: SelectBeachIntent.self, provider: TideTimelineProvider()) { entry in
            TideWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(DeepLink.beach(entry.beach.id).url)
        }
        .configurationDisplayName("Tides")
        .description("The next high or low tide and the beach score.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct TideWidgetView: View {
    let entry: TideEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.beach.name)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            nextTide
            if let score = entry.score, !score.factors.contains(.dark) {
                scoreLabel(score)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .redacted(reason: entry.tides == nil ? .placeholder : [])
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.beach.name)
                    .font(.headline)
                    .lineLimit(1)
                nextTide
                Spacer(minLength: 0)
                if let window = entry.bestWindow {
                    Text("Best \(Format.timeRange(window.start, window.end))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                } else if let score = entry.score, !score.factors.contains(.dark) {
                    scoreLabel(score)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            miniChart
                .frame(maxWidth: .infinity)
        }
        .redacted(reason: entry.tides == nil ? .placeholder : [])
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.beach.name)
                .font(.headline)
                .widgetAccentable()
            if let next = entry.nextExtreme {
                Text("\(Text(next.kind.label)) \(Format.time(next.time))")
            }
            if let score = entry.score, !score.factors.contains(.dark) {
                Text("Score \(score.value)")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    @ViewBuilder
    private var nextTide: some View {
        if let next = entry.nextExtreme {
            Label {
                VStack(alignment: .leading, spacing: 0) {
                    Text(next.kind.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Format.time(next.time))
                        .font(.title3.weight(.semibold))
                        .minimumScaleFactor(0.7)
                    Text(Format.height(next.heightMeters))
                        .font(.caption)
                }
            } icon: {
                Image(systemName: next.kind.symbolName)
                    .foregroundStyle(.tint)
            }
        } else {
            Text("Tides unavailable")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func scoreLabel(_ score: HourScore) -> some View {
        let rating = ScoreRating(score.value)
        return HStack(spacing: 4) {
            Circle().fill(rating.color).frame(width: 8, height: 8)
            Text("\(Text(rating.label)) · \(score.value)")
                .font(.caption.weight(.medium))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Beach score \(score.value), \(Text(rating.label))"))
    }

    private var miniChart: some View {
        Chart {
            ForEach(entry.todaysPoints, id: \.time) { point in
                AreaMark(x: .value("Time", point.time), y: .value("Height", Format.displayHeight(point.heightMeters)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.accentColor.opacity(0.25))
                LineMark(x: .value("Time", point.time), y: .value("Height", Format.displayHeight(point.heightMeters)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.accentColor)
            }
            RuleMark(x: .value("Now", entry.date))
                .foregroundStyle(Color.orange)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityHidden(true)
    }
}
