import CoastwatchCore
import Foundation
import Observation

@MainActor
@Observable
final class TidePoolPlannerViewModel {
    struct Plan {
        /// Lows the beach forecast covers.
        let soon: [TidePoolTime]
        /// Later lows, by month.
        let later: [Month]
        let alertsAreUnverified: Bool
        /// When the oldest part of the beach forecast was downloaded.
        let forecastTime: Date?
    }

    struct Month: Identifiable {
        /// The month's first low.
        let id: Date
        let times: [TidePoolTime]
    }

    private(set) var state: LoadState<Plan> = .idle
    private(set) var beach: Beach
    private(set) var reminderIDs: Set<String>
    /// Shown as an alert until dismissed.
    var reminderProblem: TidePoolReminderError?

    let beaches = TidePoolPlanner.beaches
    private let service: BeachForecastService
    private let tides: any TideRepository
    private let flags: FeatureFlagStore
    private let reminders: TidePoolReminders
    private let clock: any DateProviding

    init(service: BeachForecastService, tides: any TideRepository, flags: FeatureFlagStore, favorites: FavoritesStore,
         reminders: TidePoolReminders, clock: any DateProviding) {
        self.service = service
        self.tides = tides
        self.flags = flags
        self.reminders = reminders
        self.clock = clock
        self.beach = beaches.first(where: favorites.contains) ?? beaches[0]
        self.reminderIDs = Set(reminders.store.reminders.map(\.id))
    }

    var showsSafety: Bool { flags.isEnabled(.safetyAlerts) }
    var remindersPaused: Bool { flags.alertsPaused }

    func select(beachID: String) {
        guard let chosen = beaches.first(where: { $0.id == beachID }), chosen != beach else { return }
        beach = chosen
        state = .loading
    }

    func load() async { await load(.returnCacheElseLoad) }
    func refresh() async { await load(.reloadIgnoringCache) }

    private func load(_ policy: RefreshPolicy) async {
        let beach = beach
        let now = clock.now()
        if state.value == nil { state = .loading }
        async let report = service.report(for: beach, activity: .tidePools, includesSafety: showsSafety, policy: policy)
        let result: Result<[TideExtreme], LoadFailure>
        do {
            result = .success(try await tides.extremes(for: beach.tideStation, startingOn: now, days: TidePoolPlanner.daysAhead, policy: policy).value)
        } catch {
            result = .failure(LoadFailure(error))
        }
        let loadedReport = await report
        // Leaving the screen or choosing another beach makes this result out of date.
        guard !Task.isCancelled, beach == self.beach else { return }
        reminderIDs = Set(reminders.store.reminders.map(\.id))
        switch result {
        case .success(let extremes):
            state = .loaded(Self.plan(TidePoolPlanner().times(at: beach, extremes: extremes, report: loadedReport, now: now),
                                      alertsAreUnverified: loadedReport.alertsAreUnverified,
                                      forecastTime: loadedReport.oldestFetch))
        case .failure(let failure):
            state = .failed(failure)
        }
    }

    private static func plan(_ times: [TidePoolTime], alertsAreUnverified: Bool, forecastTime: Date?) -> Plan {
        var months: [Month] = []
        for time in times where time.conditions == nil {
            if let last = months.last, PacificTime.calendar.isDate(last.id, equalTo: time.low.time, toGranularity: .month) {
                months[months.count - 1] = Month(id: last.id, times: last.times + [time])
            } else {
                months.append(Month(id: time.low.time, times: [time]))
            }
        }
        return Plan(soon: times.filter { $0.conditions != nil }, later: months, alertsAreUnverified: alertsAreUnverified,
                    forecastTime: forecastTime)
    }

    // MARK: - Sharing

    var showsSharing: Bool { flags.isEnabled(.planSharing) }

    func planToShare(_ time: TidePoolTime) -> BeachPlan {
        BeachPlan(time, forecastTime: state.value?.forecastTime, includesSafety: showsSafety,
                  alertsAreUnverified: state.value?.alertsAreUnverified ?? true)
    }

    // MARK: - Reminders

    func hasReminder(_ time: TidePoolTime) -> Bool { reminderIDs.contains(time.id) }

    /// A reminder comes a day ahead, so there's none to offer for a low sooner than that.
    func canRemind(_ time: TidePoolTime) -> Bool {
        hasReminder(time) || (!remindersPaused && TidePoolReminder(time).fireDate > clock.now())
    }

    func toggleReminder(_ time: TidePoolTime) async {
        if hasReminder(time) {
            await reminders.remove(id: time.id)
        } else {
            do {
                try await reminders.add(TidePoolReminder(time))
            } catch {
                reminderProblem = error
            }
        }
        reminderIDs = Set(reminders.store.reminders.map(\.id))
    }
}

extension TidePoolReminderError {
    var message: LocalizedStringResource {
        switch self {
        case .denied: "Notifications are turned off for Coastwatch. Allow them in the Settings app to get alerts."
        case .paused: "Alerts are temporarily paused. Your settings are kept."
        case .limitReached: "You've reached the limit of \(TidePoolReminders.maximumCount) reminders. Remove one to add another."
        case .tooLate: "This low tide is less than a day away."
        case .schedulingFailed: "Please try again."
        }
    }
}
