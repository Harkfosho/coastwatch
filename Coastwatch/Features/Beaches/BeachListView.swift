import CoastwatchCore
import SwiftUI

struct BeachListView: View {
    @Bindable var viewModel: BeachListViewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            if let notice = locationNotice {
                Section {
                    Label(notice, systemImage: "location.slash")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if viewModel.showsBestToday { BestTodaySection(viewModel: viewModel) }
            if viewModel.showsTidePoolPlanner {
                Section {
                    NavigationLink(value: TidePoolPlannerRoute()) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Tide pool planner").font(.headline)
                                Text("The best low tides for the next 90 days")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "fish")
                        }
                    }
                    .accessibilityIdentifier("tidePoolPlanner")
                }
            }
            if !viewModel.favoriteBeaches.isEmpty {
                Section("Favorites") {
                    ForEach(viewModel.favoriteBeaches) { row(for: $0) }
                }
            }
            if !viewModel.otherBeaches.isEmpty {
                Section(viewModel.isSortedByDistance ? "Nearest first" : "San Diego, north to south") {
                    ForEach(viewModel.otherBeaches) { row(for: $0) }
                }
            }
        }
        .overlay {
            if viewModel.visibleBeaches.isEmpty {
                if viewModel.filters.isEmpty {
                    ContentUnavailableView.search(text: viewModel.searchText)
                } else {
                    ContentUnavailableView {
                        Label("No Matching Beaches", systemImage: "line.3.horizontal.decrease")
                    } actions: {
                        Button("Clear Filters") { viewModel.clearFilters() }
                    }
                }
            }
        }
        .navigationTitle("Beaches")
        .task { await viewModel.loadRanking() }
        .refreshable { await viewModel.refresh() }
        .onChange(of: scenePhase) { _, phase in
            // The app can come back hours later with this screen still open.
            if phase == .active { Task { await viewModel.loadRanking() } }
        }
        .searchable(text: $viewModel.searchText, prompt: Text("Search beaches"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                filterMenu
            }
            if viewModel.isNearestAvailable {
                ToolbarItem(placement: .topBarTrailing) {
                    nearestButton
                }
            }
        }
    }

    private func row(for beach: Beach) -> some View {
        NavigationLink(value: beach) {
            BeachRow(
                beach: beach,
                distanceKilometers: viewModel.distanceKilometers(to: beach),
                isFavorite: viewModel.favorites.contains(beach),
                toggleFavorite: { viewModel.toggleFavorite(beach) }
            )
        }
        .accessibilityIdentifier("beachRow.\(beach.id)")
    }

    private var filterMenu: some View {
        Menu {
            ForEach(BeachFeature.allCases) { feature in
                Toggle(isOn: Binding(
                    get: { viewModel.filters.contains(feature) },
                    set: { viewModel.setFilter(feature, isOn: $0) }
                )) {
                    Label { Text(feature.label) } icon: { Image(systemName: feature.symbolName) }
                }
            }
            if !viewModel.filters.isEmpty {
                Divider()
                Button("Clear Filters", systemImage: "xmark") { viewModel.clearFilters() }
            }
        } label: {
            Label("Filter beaches", systemImage: viewModel.filters.isEmpty
                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityValue(viewModel.filters.isEmpty ? Text("Off") : Text("On"))
        .accessibilityIdentifier("filterMenu")
    }

    @ViewBuilder
    private var nearestButton: some View {
        if viewModel.locationStatus == .locating {
            ProgressView()
                .accessibilityLabel(Text("Finding your location"))
        } else {
            Button {
                Task { await viewModel.toggleNearest() }
            } label: {
                Label(
                    viewModel.isSortedByDistance ? "Stop sorting by distance" : "Sort by distance",
                    systemImage: viewModel.isSortedByDistance ? "location.fill" : "location"
                )
            }
            .accessibilityIdentifier("nearestButton")
        }
    }

    private var locationNotice: LocalizedStringResource? {
        switch viewModel.locationStatus {
        case .denied: "Location access is off. Turn it on in Settings to sort beaches by distance."
        case .failed: "Couldn't find your location. Try again in a moment."
        default: nil
        }
    }
}

struct BeachRow: View {
    let beach: Beach
    let distanceKilometers: Double?
    let isFavorite: Bool
    let toggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(beach.name)
                    .font(.headline)
                HStack(spacing: 4) {
                    Text(beach.neighborhood)
                    if let distanceKilometers {
                        Text(verbatim: "·")
                        Text(Format.distance(kilometers: distanceKilometers))
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
                    .imageScale(.large)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isFavorite ? Text("Remove \(beach.name) from favorites") : Text("Add \(beach.name) to favorites"))
            .accessibilityIdentifier("favorite.\(beach.id)")
        }
        .accessibilityElement(children: .contain)
    }
}

#Preview {
    let environment = AppEnvironment.preview()
    NavigationStack {
        BeachListView(viewModel: BeachListViewModel(
            favorites: environment.favorites, flags: environment.flags, location: environment.location,
            activities: environment.activities, service: environment.services.forecast, clock: environment.services.clock))
    }
}
