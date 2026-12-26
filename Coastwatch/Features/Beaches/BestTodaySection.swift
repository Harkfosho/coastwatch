import CoastwatchCore
import SwiftUI

/// "Best today": an activity picker and the top beaches for it, or why there aren't any.
struct BestTodaySection: View {
    let viewModel: BeachListViewModel

    static let shownPicks = 3

    var body: some View {
        // The picker has its own section, so the beaches below keep their rounded corners.
        if viewModel.showsActivities {
            Section {
                ActivityPicker(selection: viewModel.activity) { viewModel.select($0) }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } header: {
                Text("Best today")
            }
            .listSectionSpacing(8)
        }
        Section {
            if let ranking = viewModel.ranking {
                ForEach(Array(ranking.picks.prefix(Self.shownPicks).enumerated()), id: \.element.id) { index, pick in
                    NavigationLink(value: pick.beach) { PickRow(pick: pick) }
                        .accessibilityIdentifier("bestBeach.\(index + 1)")
                }
                if ranking.picks.isEmpty {
                    emptyMessage(for: ranking)
                        .accessibilityIdentifier("noBestBeach")
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Comparing beaches…").foregroundStyle(.secondary)
                }
            }
        } header: {
            if !viewModel.showsActivities { Text("Best today") }
        } footer: {
            if let ranking = viewModel.ranking { footer(for: ranking) }
        }
    }

    private func warning(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "exclamationmark.triangle.fill") }
            .foregroundStyle(.orange)
    }

    @ViewBuilder
    private func emptyMessage(for ranking: BeachRanking) -> some View {
        if ranking.isMissingData {
            VStack(alignment: .leading, spacing: 8) {
                Label("Couldn't compare beaches right now.", systemImage: "wifi.slash")
                Button("Try Again") { Task { await viewModel.refresh() } }
            }
        } else if !ranking.hasSuitableBeaches {
            Label("None of these beaches suit this activity.", systemImage: "beach.umbrella")
        } else if !ranking.hasDaylightLeft {
            Label("No daylight left today. Check back in the morning.", systemImage: "moon.stars")
        } else if ranking.isLimitedBySafety {
            Label("Not recommended today. Safety concerns affect this activity.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else {
            Label("No beach has a good window left for this activity today.", systemImage: "cloud.sun")
        }
    }

    private func footer(for ranking: BeachRanking) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(ranking.activeAlerts) { alert in
                warning(Text("\(Text(alert.title)) in effect"))
            }
            if ranking.hasHighRipCurrentRisk {
                warning(Text("Rip current risk today: \(Text(RipCurrentRisk.high.label))"))
                    .accessibilityIdentifier("rankingRipRisk")
            }
            if ranking.alertsAreUnverified {
                Label("Couldn't check for current alerts.", systemImage: "wifi.slash")
                    .foregroundStyle(.orange)
            }
            if viewModel.activity.involvesWaterContact && !ranking.picks.isEmpty {
                Text("Water quality isn't included.")
                Link("Check for closures before going in", destination: SafetyCard.waterQualityURL)
                    .accessibilityIdentifier("rankingWaterQualityLink")
            }
        }
        .font(.footnote)
    }
}

private struct PickRow: View {
    let pick: BeachRanking.Pick

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let rating = ScoreRating(pick.window.averageScore)
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(pick.beach.name)
                    .font(.headline)
                Text(Format.timeRange(pick.window.start, pick.window.end))
                    .font(.subheadline)
                if !pick.window.highlights.isEmpty {
                    Text(pick.window.highlights.map { String(localized: $0.label) }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if !isStacked { Spacer(minLength: 8) }
            VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
                Text(pick.window.averageScore, format: .number)
                    .font(.title2.bold())
                Text(rating.label)
                    .font(.caption)
            }
            .foregroundStyle(rating.color)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(pick.window.averageScore) out of 100, \(Text(rating.label))"))
        }
        .accessibilityElement(children: .combine)
    }
}
