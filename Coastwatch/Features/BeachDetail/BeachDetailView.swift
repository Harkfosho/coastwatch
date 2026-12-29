import CoastwatchCore
import SwiftUI

struct BeachDetailView: View {
    @State private var viewModel: BeachDetailViewModel
    @State private var planChoice: PlanChoice?
    let favorites: FavoritesStore

    init(viewModel: BeachDetailViewModel, favorites: FavoritesStore) {
        _viewModel = State(initialValue: viewModel)
        self.favorites = favorites
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                ProgressView("Loading conditions…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let failure):
                ContentUnavailableView {
                    Label { Text(failure.title) } icon: { Image(systemName: failure.symbolName) }
                } description: {
                    Text(failure.message)
                } actions: {
                    Button("Try Again") { Task { await viewModel.retry() } }
                        .buttonStyle(.borderedProminent)
                }
            case .loaded:
                content
            }
        }
        .navigationTitle(viewModel.beach.name)
        .toolbar {
            if viewModel.showsSharing {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        planChoice = PlanChoice(plans: viewModel.plansToShare())
                    } label: {
                        Label("Share a plan", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("sharePlanButton")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    favorites.toggle(viewModel.beach)
                } label: {
                    Label(
                        favorites.contains(viewModel.beach) ? "Remove from favorites" : "Add to favorites",
                        systemImage: favorites.contains(viewModel.beach) ? "star.fill" : "star"
                    )
                }
                .accessibilityIdentifier("detailFavoriteButton")
            }
        }
        .sheet(item: $planChoice) { SharePlanSheet(plans: $0.plans) }
        .task { await viewModel.loadIfNeeded() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if viewModel.showsSafety && viewModel.safetyComesFirst { safetyCard }
                if viewModel.showsActivities {
                    ActivityPicker(selection: viewModel.activity) { viewModel.select($0) }
                }
                if let note = viewModel.unsuitableNote {
                    Label { Text(note) } icon: { Image(systemName: "info.circle") }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("unsuitableNote")
                }
                if viewModel.showsScore {
                    BeachWindowCard(
                        currentScore: viewModel.currentScore,
                        bestWindow: viewModel.bestWindow,
                        daylightScores: viewModel.daylightScores,
                        hasDaylightLeft: viewModel.hasDaylightLeft,
                        now: viewModel.now
                    )
                }
                if viewModel.showsSafety && !viewModel.safetyComesFirst { safetyCard }
                TideCard(viewModel: viewModel)
                if viewModel.showsLowTideCountdown {
                    LowTideCountdownButton(viewModel: viewModel)
                }
                ConditionsCard(
                    conditions: viewModel.currentConditions,
                    sunTimes: viewModel.report?.sunTimes,
                    isUnavailable: viewModel.conditionsUnavailable
                )
                if viewModel.showsWeekOutlook {
                    WeekOutlookCard(days: viewModel.weekOutlook, bestDay: viewModel.bestOutlookDay,
                                    showsSafety: viewModel.showsSafety,
                                    alertsAreUnverified: viewModel.alertsAreUnverified)
                }
                AmenitiesCard(beach: viewModel.beach)
                footer
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .refreshable { await viewModel.refresh() }
        .accessibilityIdentifier("beachDetail")
    }

    private var safetyCard: some View {
        SafetyCard(alerts: viewModel.alerts, ripCurrentRisk: viewModel.ripCurrentRisk,
                   isUnverified: viewModel.alertsAreUnverified,
                   isOftenClosed: viewModel.beach.hasFrequentClosures,
                   isOftenUnderAdvisory: viewModel.beach.hasFrequentAdvisories, now: viewModel.now)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let freshness = viewModel.freshness {
                Label { Text(freshness) } icon: {
                    Image(systemName: viewModel.report?.isShowingStaleData == true ? "wifi.slash" : "clock")
                }
                .accessibilityIdentifier("freshness")
            }
            Text("Tides from NOAA station \(viewModel.beach.tideStation.name). Marine and weather data by Open-Meteo.com. Not for navigation or safety decisions.")
            if viewModel.showsSafety {
                Text("Alerts and rip current risk from the National Weather Service.")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Starts or stops the Lock Screen countdown to the next low tide.
struct LowTideCountdownButton: View {
    let viewModel: BeachDetailViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                Task { await viewModel.toggleLowTideCountdown() }
            } label: {
                Label(
                    viewModel.isTrackingLowTide ? "Stop Low-Tide Countdown" : "Count Down to Low Tide",
                    systemImage: viewModel.isTrackingLowTide ? "stop.circle" : "timer"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("lowTideCountdownButton")
            if let problem = viewModel.liveActivityProblem {
                Text(problem.message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }
}

extension BeachDetailViewModel.LiveActivityProblem {
    var message: LocalizedStringResource {
        switch self {
        case .disabled: "Live Activities are turned off for Coastwatch. Turn them on in the Settings app."
        case .tooFarAway: "The next low tide is more than 8 hours away. Try again closer to the time."
        case .failed: "The countdown couldn't start. Try again in a moment."
        }
    }
}

/// A rounded section card used across the detail screen.
struct Card<Content: View>: View {
    let title: LocalizedStringResource
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label { Text(title) } icon: { Image(systemName: systemImage) }
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

#Preview {
    let environment = AppEnvironment.preview()
    NavigationStack {
        BeachDetailView(
            viewModel: BeachDetailViewModel(beach: BeachCatalog.defaultBeach, service: environment.services.forecast,
                                            flags: environment.flags, activities: environment.activities,
                                            clock: environment.services.clock),
            favorites: environment.favorites
        )
    }
}
