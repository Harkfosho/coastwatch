@testable import Coastwatch
import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

private func resolver(paused: Bool = false, flags: [FeatureFlag: Bool] = [:], defaults: UserDefaults = freshDefaults()) -> FeatureFlagResolver {
    let snapshots = RemoteFlagSnapshotStore(defaults: defaults)
    snapshots.snapshot = RemoteFlagSnapshot(flags: [:], alertsKillSwitch: paused)
    return FeatureFlagResolver(source: RemoteFeatureFlagSource(fallback: StaticFeatureFlagSource(flags), store: snapshots), defaults: defaults)
}

private func reminder(_ time: String, beachID: String = "swamis") -> TidePoolReminder {
    TidePoolReminder(beachID: beachID, low: TideExtreme(time: pacific(time), heightMeters: -0.3, kind: .low))
}

@Suite("TidePoolReminders")
struct TidePoolRemindersTests {
    private let store = TidePoolReminderStore(defaults: freshDefaults())
    private let clock = FixedDateProvider(Fixtures.referenceDate)

    private func make(_ notifications: RecordingNotifications, flags: FeatureFlagResolver = resolver()) -> TidePoolReminders {
        TidePoolReminders(store: store, flags: flags, notifications: notifications, clock: clock)
    }

    @Test("Schedules a day before the low, and removing it cancels")
    func addAndRemove() async throws {
        let notifications = RecordingNotifications()
        let reminders = make(notifications)
        let item = reminder("2027-01-21 14:48")
        try await reminders.add(item)
        #expect(notifications.scheduled == ["reminder.\(item.id)": pacific("2027-01-20 14:48")])
        #expect(store.reminders == [item])
        #expect(notifications.postedIDs.isEmpty)

        await reminders.remove(id: item.id)
        #expect(notifications.scheduled.isEmpty)
        #expect(store.reminders.isEmpty)
    }

    @Test("Refuses when denied, paused, too late or full, and saves nothing")
    func refusals() async throws {
        let item = reminder("2027-01-21 14:48")
        await #expect(throws: TidePoolReminderError.denied) { try await make(RecordingNotifications(granted: false)).add(item) }
        await #expect(throws: TidePoolReminderError.paused) { try await make(RecordingNotifications(), flags: resolver(paused: true)).add(item) }
        await #expect(throws: TidePoolReminderError.tooLate) { try await make(RecordingNotifications()).add(reminder("2026-12-07 11:59")) }
        #expect(store.reminders.isEmpty)

        store.reminders = (0..<TidePoolReminders.maximumCount).map {
            TidePoolReminder(beachID: "swamis", low: TideExtreme(time: item.low.time.addingTimeInterval(Double($0 + 1) * 60), heightMeters: 0, kind: .low))
        }
        await #expect(throws: TidePoolReminderError.limitReached) { try await make(RecordingNotifications()).add(item) }
    }

    @Test("A remote pause cancels reminders but keeps them, and lifting it restores them")
    func pauseAndResume() async throws {
        let notifications = RecordingNotifications()
        let item = reminder("2027-01-21 14:48")
        try await make(notifications).add(item)

        let paused = make(notifications, flags: resolver(paused: true))
        await paused.sync()
        #expect(notifications.scheduled.isEmpty)
        #expect(paused.activeIDs.isEmpty)
        #expect(store.reminders == [item])

        await make(notifications).sync()
        #expect(notifications.scheduled.count == 1)
    }

    @Test("Sync drops past lows and leaves other notifications alone")
    func prunes() async throws {
        let notifications = RecordingNotifications()
        try await notifications.schedule(identifier: "other", title: "", body: "", deepLink: .quakes, at: .now)
        store.reminders = [reminder("2026-12-05 13:30"), reminder("2026-12-07 10:00")]
        await make(notifications).sync()
        // The second low is still ahead, but its reminder time has gone by: kept, not rescheduled.
        #expect(store.reminders == [reminder("2026-12-07 10:00")])
        #expect(Array(notifications.scheduled.keys) == ["other"])
    }

    @Test("The background refresh carries a pause to reminders, and runs while any are set")
    func backgroundRefresh() async throws {
        let notifications = RecordingNotifications()
        try await make(notifications).add(reminder("2027-01-21 14:48"))
        func refresh(_ flags: FeatureFlagResolver) -> AlertRefresh {
            makeAlertRefresh(quakes: [], quakePreferences: QuakeAlertPreferences(defaults: freshDefaults()),
                             lowTidePreferences: LowTideAlertPreferences(defaults: freshDefaults()), flags: flags,
                             notifications: notifications, scheduler: RecordingScheduler(), reminderStore: store)
        }
        #expect(refresh(resolver()).isActive)
        await refresh(resolver(paused: true)).run()
        #expect(notifications.scheduled.isEmpty)
    }

    @Test("The text names the beach and says to check conditions")
    func text() {
        let item = reminder("2027-01-21 14:48")
        #expect(TidePoolReminders.title(for: item.beach!).contains("Swami's"))
        #expect(TidePoolReminders.body(for: item).contains("Check waves"))
    }
}

@MainActor
@Suite("TidePoolPlannerViewModel")
struct TidePoolPlannerViewModelTests {
    private func make(http: any HTTPClient = FixtureHTTPClient(), favorite: String? = nil, granted: Bool = true)
        -> (TidePoolPlannerViewModel, RecordingNotifications) {
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(Fixtures.referenceDate))
        let defaults = freshDefaults()
        let favorites = FavoritesStore(defaults: defaults)
        if let beach = favorite.flatMap(BeachCatalog.beach) { favorites.toggle(beach) }
        let flags = makeFlags(defaults: defaults)
        let notifications = RecordingNotifications(granted: granted)
        let reminders = TidePoolReminders(store: TidePoolReminderStore(defaults: defaults), flags: flags.resolver,
                                          notifications: notifications, clock: services.clock)
        return (TidePoolPlannerViewModel(service: services.forecast, tides: services.tides, flags: flags, favorites: favorites,
                                         reminders: reminders, clock: services.clock), notifications)
    }

    @Test("Separates forecast days from later months")
    func loads() async throws {
        let (viewModel, _) = make()
        await viewModel.load()
        let plan = try #require(viewModel.state.value)
        #expect(plan.soon.allSatisfy { $0.conditions != nil })
        #expect(plan.soon.first?.low.time == pacific("2026-12-06 14:04"))
        #expect(plan.later.map { PacificTime.calendar.component(.month, from: $0.id) } == [12, 1, 2, 3])
        #expect(plan.later.flatMap(\.times).allSatisfy { $0.conditions == nil })
        #expect(!plan.alertsAreUnverified)
    }

    @Test("Starts at a favorite tide pool beach, and ignores other favorites")
    func startingBeach() {
        #expect(make(favorite: "ocean-beach").0.beach.id == "ocean-beach")
        #expect(make(favorite: "coronado").0.beach.id == "swamis")
    }

    @Test("Offline shows the failure, and choosing another beach starts over")
    func offline() async {
        let (viewModel, _) = make(http: OfflineHTTPClient())
        await viewModel.load()
        guard case .failed(let failure) = viewModel.state else { Issue.record("Expected a failure"); return }
        #expect(failure.kind == .offline)
        viewModel.select(beachID: "tide-beach")
        #expect(viewModel.beach.id == "tide-beach")
        guard case .loading = viewModel.state else { Issue.record("Expected loading"); return }
    }

    @Test("An alerts outage is stated")
    func unverified() async {
        let (viewModel, _) = make(http: HazardFixtureClient(alertsFail: true))
        await viewModel.load()
        #expect(viewModel.state.value?.alertsAreUnverified == true)
    }

    @Test("Toggles a reminder, and offers none less than a day ahead")
    func reminders() async throws {
        let (viewModel, notifications) = make()
        await viewModel.load()
        let plan = try #require(viewModel.state.value)
        #expect(!viewModel.canRemind(plan.soon[0]))
        let later = try #require(plan.later.first?.times.first)
        #expect(viewModel.canRemind(later))
        await viewModel.toggleReminder(later)
        #expect(viewModel.hasReminder(later))
        #expect(notifications.scheduled.count == 1)
        await viewModel.toggleReminder(later)
        #expect(!viewModel.hasReminder(later))
        #expect(notifications.scheduled.isEmpty)
    }

    @Test("Denied notifications are explained and no reminder is shown as set")
    func denied() async throws {
        let (viewModel, _) = make(granted: false)
        await viewModel.load()
        let later = try #require(viewModel.state.value?.later.first?.times.first)
        await viewModel.toggleReminder(later)
        #expect(viewModel.reminderProblem == .denied)
        #expect(!viewModel.hasReminder(later))
    }
}
