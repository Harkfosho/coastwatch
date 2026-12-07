import CoastwatchCore
import SwiftUI

struct BeachDetailView: View {
    @State private var viewModel: BeachDetailViewModel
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
        .task { await viewModel.loadIfNeeded() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if viewModel.showsScore {
                    BeachWindowCard(
                        currentScore: viewModel.currentScore,
                        bestWindow: viewModel.bestWindow,
                        daylightScores: viewModel.daylightScores,
                        now: viewModel.now
                    )
                }
                TideCard(viewModel: viewModel)
                ConditionsCard(
                    conditions: viewModel.currentConditions,
                    sunTimes: viewModel.report?.sunTimes,
                    isUnavailable: viewModel.conditionsUnavailable
                )
                footer
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .refreshable { await viewModel.refresh() }
        .accessibilityIdentifier("beachDetail")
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
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                                            flags: environment.flags, clock: environment.services.clock),
            favorites: environment.favorites
        )
    }
}
