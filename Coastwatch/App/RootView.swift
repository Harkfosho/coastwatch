import CoastwatchCore
import SwiftUI
import WidgetKit

enum AppTab: Hashable {
    case beaches, quakes, settings
}

struct RootView: View {
    let environment: AppEnvironment
    @State private var selectedTab: AppTab = .beaches
    @State private var beachPath = NavigationPath()
    @State private var beachList: BeachListViewModel
    @State private var quakes: QuakesViewModel
    @State private var settings: SettingsViewModel

    init(environment: AppEnvironment) {
        self.environment = environment
        _beachList = State(initialValue: BeachListViewModel(
            favorites: environment.favorites, flags: environment.flags, location: environment.location,
            activities: environment.activities, service: environment.services.forecast, clock: environment.services.clock))
        _quakes = State(initialValue: QuakesViewModel(
            repository: environment.services.quakes, clock: environment.services.clock))
        _settings = State(initialValue: SettingsViewModel(
            flags: environment.flags, cache: environment.services.cache, preferences: environment.alertPreferences,
            lowTidePreferences: environment.lowTidePreferences,
            notifications: environment.notifications, alertRefresh: environment.alertRefresh))
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Beaches", systemImage: "beach.umbrella", value: AppTab.beaches) {
                NavigationStack(path: $beachPath) {
                    BeachListView(viewModel: beachList)
                        .navigationDestination(for: Beach.self) { beach in
                            BeachDetailView(
                                viewModel: BeachDetailViewModel(
                                    beach: beach,
                                    service: environment.services.forecast,
                                    flags: environment.flags,
                                    activities: environment.activities,
                                    clock: environment.services.clock,
                                    liveActivities: environment.liveActivities
                                ),
                                favorites: environment.favorites
                            )
                        }
                        .navigationDestination(for: TidePoolPlannerRoute.self) { _ in
                            TidePoolPlannerView(viewModel: TidePoolPlannerViewModel(
                                service: environment.services.forecast, tides: environment.services.tides,
                                flags: environment.flags, favorites: environment.favorites,
                                reminders: environment.tidePoolReminders, clock: environment.services.clock))
                        }
                }
            }
            .accessibilityIdentifier("tab.beaches")

            if environment.flags.isEnabled(.quakesTab) {
                Tab("Quakes", systemImage: "waveform.path.ecg", value: AppTab.quakes) {
                    QuakesView(viewModel: quakes)
                }
                .accessibilityIdentifier("tab.quakes")
            }

            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView(viewModel: settings)
            }
            .accessibilityIdentifier("tab.settings")
        }
        .onOpenURL(perform: open)
        // The widgets score for the same activity.
        .onChange(of: environment.activities.activity) { WidgetCenter.shared.reloadAllTimelines() }
        .onChange(of: environment.flags.isEnabled(.quakesTab)) { _, enabled in
            if !enabled && selectedTab == .quakes { selectedTab = .settings }
        }
    }

    private func open(_ url: URL) {
        switch DeepLink(url: url) {
        case .beach(let id):
            guard let beach = BeachCatalog.beach(id: id) else { return }
            selectedTab = .beaches
            beachPath = NavigationPath([beach])
        case .quakes where environment.flags.isEnabled(.quakesTab):
            selectedTab = .quakes
        default:
            AppLog.navigation.notice("Ignored URL \(url.absoluteString, privacy: .public)")
        }
    }
}

#Preview {
    RootView(environment: .preview())
}
