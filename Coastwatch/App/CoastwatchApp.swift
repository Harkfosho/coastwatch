import CoastwatchCore
import SwiftUI

@main
struct CoastwatchApp: App {
    @State private var environment = AppEnvironment.makeForLaunch()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        CoastwatchShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        let checker = environment.alertChecker
        WindowGroup {
            RootView(environment: environment)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Task { await checker.scheduleNextCheck() } }
        }
        .backgroundTask(.appRefresh(QuakeAlertChecker.taskIdentifier)) {
            await checker.check()
            await checker.scheduleNextCheck()
        }
    }
}
