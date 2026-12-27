import CoastwatchCore
import Foundation
import os

/// The one background app refresh task. It runs every alert check, then asks for the next
/// refresh if any alert is still switched on.
struct AlertRefresh: Sendable {
    /// Kept from the first release, when quakes were the only alert, so the identifier in
    /// Info.plist and any refresh already scheduled stay valid.
    static let taskIdentifier = "app.coastwatch.quake-check"
    static let refreshInterval: TimeInterval = 30 * 60
    private static let logger = Logger(subsystem: "app.coastwatch", category: "alerts")

    let quakes: QuakeAlertChecker
    let lowTides: LowTideAlertChecker
    /// iOS delivers these by itself; the refresh is how a remote pause reaches them.
    let reminders: TidePoolReminders
    let scheduler: any BackgroundScheduling
    let clock: any DateProviding
    /// Refreshed first, so a kill switch flipped since the last launch takes effect.
    var remoteFlags: RemoteFeatureFlagFetcher?

    var isActive: Bool { quakes.isActive || lowTides.isActive || !reminders.activeIDs.isEmpty }

    func run() async {
        await remoteFlags?.refresh()
        await reminders.sync()
        async let quakeAlerts = quakes.check()
        async let lowTideAlerts = lowTides.check()
        _ = await (quakeAlerts, lowTideAlerts)
    }

    func scheduleNextCheck() async {
        guard isActive else { return }
        do {
            try await scheduler.scheduleAppRefresh(
                identifier: Self.taskIdentifier,
                earliestBegin: clock.now().addingTimeInterval(Self.refreshInterval)
            )
        } catch {
            Self.logger.error("Could not schedule alert refresh: \(error.localizedDescription, privacy: .public)")
        }
    }
}
