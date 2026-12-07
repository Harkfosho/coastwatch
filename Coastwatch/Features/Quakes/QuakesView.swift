import CoastwatchCore
import MapKit
import SwiftUI

struct QuakesView: View {
    @Bindable var viewModel: QuakesViewModel

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .idle, .loading:
                    ProgressView("Loading earthquakes…")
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
            .navigationTitle("Quakes")
            .toolbar { filterMenu }
            .sheet(item: $viewModel.selectedQuake) { quake in
                QuakeDetailView(quake: quake, distanceKilometers: viewModel.distanceKilometers(quake), now: viewModel.now)
                    .presentationDetents([.medium, .large])
            }
        }
        .task { await viewModel.loadIfNeeded() }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Picker("Display", selection: $viewModel.displayMode) {
                ForEach(QuakesViewModel.DisplayMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .bottom])
            .accessibilityIdentifier("quakeDisplayPicker")

            switch viewModel.displayMode {
            case .list: list
            case .map: QuakeMapView(quakes: viewModel.visibleQuakes, center: viewModel.query.center, selection: $viewModel.selectedQuake)
            }
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(viewModel.visibleQuakes) { quake in
                    Button {
                        viewModel.selectedQuake = quake
                    } label: {
                        QuakeRow(quake: quake, distanceKilometers: viewModel.distanceKilometers(quake), now: viewModel.now)
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("quakeRow.\(quake.id)")
                }
            } header: {
                Text("\(viewModel.visibleQuakes.count) within \(Format.distance(kilometers: viewModel.query.radiusKilometers)) of San Diego · \(Text(viewModel.timeWindow.label))")
                    .accessibilityIdentifier("quakeSummary")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let freshness = viewModel.freshness { Text(freshness) }
                    Text("Data: USGS Earthquake Hazards Program.")
                }
            }
        }
        .overlay {
            if viewModel.visibleQuakes.isEmpty {
                ContentUnavailableView("No earthquakes", systemImage: "checkmark.seal",
                                       description: Text("Nothing matches these filters."))
            }
        }
        .refreshable { await viewModel.refresh() }
    }

    private var filterMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Magnitude", selection: $viewModel.magnitudeFilter) {
                    ForEach(QuakesViewModel.MagnitudeFilter.allCases) { Text($0.label).tag($0) }
                }
                Picker("Time", selection: $viewModel.timeWindow) {
                    ForEach(QuakesViewModel.TimeWindow.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                Label("Filter", systemImage: "line.3.horizontal.decrease.circle")
            }
            .accessibilityIdentifier("quakeFilterMenu")
        }
    }
}

struct QuakeRow: View {
    let quake: Quake
    let distanceKilometers: Double
    let now: Date

    var body: some View {
        HStack(spacing: 12) {
            MagnitudeBadge(magnitude: quake.magnitude)
            VStack(alignment: .leading, spacing: 2) {
                Text(quake.place)
                    .font(.body)
                    .lineLimit(2)
                Text("\(Format.distance(kilometers: distanceKilometers)) away · \(quake.time.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(.current)))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Magnitude \(Format.magnitude(quake.magnitude)), \(quake.place), \(Format.distance(kilometers: distanceKilometers)) from San Diego, \(Format.dayAndTime(quake.time))"))
    }
}

struct MagnitudeBadge: View {
    let magnitude: Double
    @ScaledMetric(relativeTo: .body) private var size: Double = 44

    var body: some View {
        Text(Format.magnitude(magnitude))
            .font(.headline.monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Self.color(for: magnitude), in: Circle())
            .accessibilityHidden(true)
    }

    static func color(for magnitude: Double) -> Color {
        switch magnitude {
        case ..<3: .teal
        case ..<4: .orange
        case ..<5: .red
        default: .purple
        }
    }
}

struct QuakeMapView: View {
    let quakes: [Quake]
    let center: Coordinate
    @Binding var selection: Quake?

    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
            span: MKCoordinateSpan(latitudeDelta: 6, longitudeDelta: 6)
        ))) {
            Marker("San Diego", systemImage: "building.2", coordinate: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude))
                .tint(.blue)
            ForEach(quakes) { quake in
                Annotation(Format.magnitude(quake.magnitude), coordinate: CLLocationCoordinate2D(latitude: quake.coordinate.latitude, longitude: quake.coordinate.longitude)) {
                    Button {
                        selection = quake
                    } label: {
                        Circle()
                            .fill(MagnitudeBadge.color(for: quake.magnitude).opacity(0.75))
                            .stroke(.white, lineWidth: 1.5)
                            .frame(width: 10 + quake.magnitude * 6, height: 10 + quake.magnitude * 6)
                    }
                    .accessibilityLabel(Text("Magnitude \(Format.magnitude(quake.magnitude)), \(quake.place)"))
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .accessibilityIdentifier("quakeMap")
    }
}

struct QuakeDetailView: View {
    let quake: Quake
    let distanceKilometers: Double
    let now: Date

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        MagnitudeBadge(magnitude: quake.magnitude)
                            .scaleEffect(1.4)
                            .padding(8)
                        Text(quake.place)
                            .font(.title3.weight(.semibold))
                    }
                    .accessibilityElement(children: .combine)
                }
                Section {
                    LabeledContent("Magnitude", value: Format.magnitude(quake.magnitude))
                    LabeledContent("When", value: Format.dayAndTime(quake.time))
                    LabeledContent("Depth", value: Format.distance(kilometers: quake.depthKilometers))
                    LabeledContent("From San Diego", value: Format.distance(kilometers: distanceKilometers))
                    LabeledContent("Location", value: "\(quake.coordinate.latitude.formatted(.number.precision(.fractionLength(3)))), \(quake.coordinate.longitude.formatted(.number.precision(.fractionLength(3))))")
                }
                Section {
                    Map(initialPosition: .region(MKCoordinateRegion(
                        center: CLLocationCoordinate2D(latitude: quake.coordinate.latitude, longitude: quake.coordinate.longitude),
                        span: MKCoordinateSpan(latitudeDelta: 1.5, longitudeDelta: 1.5)
                    ))) {
                        Marker(Format.magnitude(quake.magnitude), systemImage: "waveform.path.ecg",
                               coordinate: CLLocationCoordinate2D(latitude: quake.coordinate.latitude, longitude: quake.coordinate.longitude))
                            .tint(MagnitudeBadge.color(for: quake.magnitude))
                    }
                    .frame(height: 200)
                    .listRowInsets(EdgeInsets())
                    .accessibilityHidden(true)
                }
                if let url = quake.detailURL {
                    Section {
                        Link(destination: url) {
                            Label("View on USGS", systemImage: "safari")
                        }
                    }
                }
            }
            .navigationTitle("Earthquake")
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityIdentifier("quakeDetail")
    }
}
