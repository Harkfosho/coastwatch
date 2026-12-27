import CoastwatchCore
import SwiftUI
import UserNotifications

@main
struct CoastwatchApp: App {
    @State private var environment = AppEnvironment.makeForLaunch()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        CoastwatchShortcuts.updateAppShortcutParameters()
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
    }

    var body: some Scene {
        let refresh = environment.alertRefresh
        WindowGroup {
            RootView(environment: environment)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task {
                    await environment.refreshRemoteFlags()
                    await environment.tidePoolReminders.sync()
                    await environment.liveActivities?.endFinished(now: environment.services.clock.now())
                }
            case .background: Task { await refresh.scheduleNextCheck() }
            default: break
            }
        }
        .backgroundTask(.appRefresh(AlertRefresh.taskIdentifier)) {
            await refresh.run()
            await refresh.scheduleNextCheck()
        }
    }
}
