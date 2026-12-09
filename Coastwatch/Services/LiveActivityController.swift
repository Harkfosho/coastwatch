import ActivityKit
import CoastwatchCore
import Foundation
import os

enum LiveActivityError: Error, Equatable {
    /// Live Activities are turned off for Coastwatch in the Settings app.
    case disabled
}

/// Starts and ends the low-tide Live Activity. A protocol so the view model is tested without ActivityKit.
@MainActor
protocol LiveActivityControlling {
    func isTrackingLowTide(beachID: String) -> Bool
    func startLowTide(beach: Beach, low: TideExtreme) async throws
    func endLowTide(beachID: String) async
    /// Ends activities whose low tide has passed. Live Activities cannot end themselves without
    /// a push server, so the app tidies up whenever it runs.
    func endFinished(now: Date) async
}

@MainActor
struct ActivityKitLiveActivities: LiveActivityControlling {
    /// The countdown stays on the Lock Screen this long after the low, then goes away.
    nonisolated static let lingerAfterLow: TimeInterval = 30 * 60
    private static let logger = Logger(subsystem: "dev.harkirat.coastwatch", category: "live-activity")

    private var activities: [Activity<LowTideActivityAttributes>] {
        Activity<LowTideActivityAttributes>.activities
    }

    func isTrackingLowTide(beachID: String) -> Bool {
        activities.contains { $0.attributes.beachID == beachID && $0.activityState == .active }
    }

    func startLowTide(beach: Beach, low: TideExtreme) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw LiveActivityError.disabled }
        await endLowTide(beachID: beach.id)
        let state = LowTideActivityAttributes.ContentState(lowTideTime: low.time, heightMeters: low.heightMeters)
        do {
            _ = try Activity.request(
                attributes: LowTideActivityAttributes(beachID: beach.id, beachName: beach.name),
                content: ActivityContent(state: state, staleDate: low.time),
                pushType: nil
            )
        } catch {
            Self.logger.error("Could not start low-tide activity: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    // Nonisolated: `Activity` is not Sendable, so it must not cross from the main actor into `end`.
    nonisolated func endLowTide(beachID: String) async {
        for activity in Activity<LowTideActivityAttributes>.activities where activity.attributes.beachID == beachID {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    nonisolated func endFinished(now: Date) async {
        for activity in Activity<LowTideActivityAttributes>.activities where activity.content.state.lowTideTime <= now {
            let dismissAt = activity.content.state.lowTideTime.addingTimeInterval(Self.lingerAfterLow)
            await activity.end(nil, dismissalPolicy: dismissAt > now ? .after(dismissAt) : .immediate)
        }
    }
}
