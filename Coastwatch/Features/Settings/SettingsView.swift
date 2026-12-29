import CoastwatchCore
import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel
    @State private var confirmingClear = false

    var body: some View {
        NavigationStack {
            Form {
                if viewModel.flags.alertsPaused && (viewModel.showsAlertSettings || viewModel.showsLowTideSettings) {
                    Section {
                        Label("Alerts are temporarily paused. Your settings are kept.",
                              systemImage: "bell.slash")
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("alertsPaused")
                    }
                }
                if viewModel.showsAlertSettings { alertsSection }
                if viewModel.showsLowTideSettings { lowTideSection }
                cacheSection
                #if DEBUG
                flagsSection
                #endif
                aboutSection
            }
            .navigationTitle("Settings")
            .task { await viewModel.refreshCacheSummary() }
        }
    }

    private var alertsSection: some View {
        Section {
            Toggle("Nearby earthquake alerts", isOn: Binding(
                get: { viewModel.alertSettings.isEnabled },
                set: { enabled in Task { await viewModel.setAlertsEnabled(enabled) } }
            ))
            .accessibilityIdentifier("alertsToggle")
            if viewModel.alertSettings.isEnabled {
                Picker("Minimum magnitude", selection: Binding(
                    get: { viewModel.alertSettings.minimumMagnitude },
                    set: { viewModel.setMinimumMagnitude($0) }
                )) {
                    ForEach(QuakeAlertSettings.magnitudeOptions, id: \.self) { Text(verbatim: "M\(Format.magnitude($0))+").tag($0) }
                }
                Picker("Within", selection: Binding(
                    get: { viewModel.alertSettings.radiusKilometers },
                    set: { viewModel.setRadius($0) }
                )) {
                    ForEach(QuakeAlertSettings.radiusOptions, id: \.self) { Text(Format.distance(kilometers: $0)).tag($0) }
                }
            }
        } header: {
            Text("Alerts")
        } footer: {
            if viewModel.notificationsDenied {
                Text("Notifications are turned off for Coastwatch. Allow them in the Settings app to get alerts.")
                    .foregroundStyle(.red)
            } else {
                Text("Checked in the background about every 30 minutes; iOS decides exactly when. Distances are from downtown San Diego.")
            }
        }
    }

    private var lowTideSection: some View {
        Section {
            Toggle("Daylight low-tide alerts", isOn: Binding(
                get: { viewModel.lowTideSettings.isEnabled },
                set: { enabled in Task { await viewModel.setLowTideAlertsEnabled(enabled) } }
            ))
            .accessibilityIdentifier("lowTideAlertsToggle")
            if viewModel.lowTideSettings.isEnabled {
                Picker("Beach", selection: Binding(
                    get: { viewModel.lowTideSettings.beach.id },
                    set: { viewModel.setLowTideBeach($0) }
                )) {
                    ForEach(BeachCatalog.all) { Text($0.name).tag($0.id) }
                }
                Picker("Tide at or below", selection: Binding(
                    get: { viewModel.lowTideSettings.thresholdMeters },
                    set: { viewModel.setLowTideThreshold($0) }
                )) {
                    ForEach(LowTideAlertSettings.thresholdOptions, id: \.self) { Text(Format.height($0)).tag($0) }
                }
            }
        } header: {
            Text("Low tides")
        } footer: {
            if viewModel.notificationsDenied {
                Text("Notifications are turned off for Coastwatch. Allow them in the Settings app to get alerts.")
                    .foregroundStyle(.red)
            } else {
                Text("Get a heads-up up to a day ahead when a low tide below this height falls between sunrise and sunset. Good for tide pools.")
            }
        }
    }

    private var cacheSection: some View {
        Section {
            LabeledContent("Saved responses", value: viewModel.cacheSummary.entryCount.formatted())
            LabeledContent("Size", value: Int64(viewModel.cacheSummary.totalBytes).formatted(.byteCount(style: .file)))
            if let oldest = viewModel.cacheSummary.oldestEntry {
                LabeledContent("Oldest", value: Format.dayAndTime(oldest))
            }
            Button("Clear Saved Data", role: .destructive) { confirmingClear = true }
                .confirmationDialog("Clear saved data?", isPresented: $confirmingClear, titleVisibility: .visible) {
                    Button("Clear", role: .destructive) { Task { await viewModel.clearCache() } }
                } message: {
                    Text("Coastwatch will download fresh data next time. Favorites and settings are kept.")
                }
        } header: {
            Text("Offline data")
        } footer: {
            Text("Tide predictions are kept for 24 hours, wave and weather forecasts for 1 hour, and earthquakes for 10 minutes. Older data is still shown when you're offline.")
        }
    }

    #if DEBUG
    private var flagsSection: some View {
        Section {
            ForEach(FeatureFlag.allCases, id: \.self) { flag in
                Toggle(isOn: Binding(
                    get: { viewModel.flags.isEnabled(flag) },
                    set: { viewModel.setFlag(flag, enabled: $0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(flag.title)
                        if viewModel.flags.isOverridden(flag) {
                            Text("Overridden on this device")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                .accessibilityIdentifier("flag.\(flag.rawValue)")
            }
            Button("Reset to Defaults") { viewModel.flags.resetAll() }
                .disabled(!FeatureFlag.allCases.contains(where: viewModel.flags.isOverridden))
        } header: {
            Text("Feature flags")
        } footer: {
            Text("Defaults ship in FeatureFlags.json and can be updated remotely. Switches here override them on this device, and the widget follows the same flags.")
        }
    }
    #endif

    private var aboutSection: some View {
        Section {
            Link(destination: URL(string: "https://tidesandcurrents.noaa.gov")!) {
                Label("NOAA Tides & Currents", systemImage: "water.waves")
            }
            Link(destination: URL(string: "https://open-meteo.com")!) {
                Label("Open-Meteo (CC BY 4.0)", systemImage: "cloud.sun")
            }
            Link(destination: SafetyCard.weatherServiceURL) {
                Label("National Weather Service San Diego", systemImage: "exclamationmark.shield")
            }
            Link(destination: URL(string: "https://www.coastal.ca.gov/access/")!) {
                Label("California Coastal Commission", systemImage: "beach.umbrella")
            }
            Link(destination: URL(string: "https://earthquake.usgs.gov")!) {
                Label("USGS Earthquake Hazards Program", systemImage: "waveform.path.ecg")
            }
        } header: {
            Text("Data sources")
        } footer: {
            Text("Coastwatch is open source. Its information is not for navigation, swimming safety or emergency decisions.")
        }
    }
}

extension FeatureFlag {
    var title: LocalizedStringResource {
        switch self {
        case .beachWindowScore: "Beach score"
        case .quakesTab: "Earthquakes tab"
        case .quakeAlerts: "Earthquake alerts"
        case .nearestBeach: "Sort by nearest beach"
        case .lowTideAlerts: "Low-tide alerts"
        case .lowTideLiveActivity: "Low-tide countdown"
        case .safetyAlerts: "Safety alerts"
        case .activityModes: "Activities"
        case .bestBeachToday: "Best beach today"
        case .weekOutlook: "7-day outlook"
        case .tidePoolPlanner: "Tide pool planner"
        case .planSharing: "Plan sharing"
        }
    }
}
