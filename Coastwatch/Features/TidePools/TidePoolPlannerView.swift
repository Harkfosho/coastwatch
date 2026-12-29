import CoastwatchCore
import SwiftUI

/// Opens the planner from the Beaches screen.
struct TidePoolPlannerRoute: Hashable {}

/// The coming three months of daylight low tides at one tide pool beach, with reminders.
struct TidePoolPlannerView: View {
    @State private var viewModel: TidePoolPlannerViewModel
    @State private var planChoice: PlanChoice?
    @Environment(\.scenePhase) private var scenePhase

    init(viewModel: TidePoolPlannerViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        List {
            Section {
                Picker("Beach", selection: Binding(
                    get: { viewModel.beach.id },
                    set: { viewModel.select(beachID: $0) }
                )) {
                    ForEach(viewModel.beaches) { Text($0.name).tag($0.id) }
                }
                .accessibilityIdentifier("plannerBeach")
                if viewModel.remindersPaused {
                    Label("Alerts are temporarily paused. Your settings are kept.", systemImage: "bell.slash")
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("Daylight low tides low enough to uncover the pools, for the next 90 days.")
            }
            switch viewModel.state {
            case .idle, .loading:
                ProgressView("Loading tides…").frame(maxWidth: .infinity)
            case .failed(let failure):
                failureSection(failure)
            case .loaded(let plan):
                sections(for: plan)
            }
        }
        .navigationTitle("Tide pool planner")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: viewModel.beach.id) { await viewModel.load() }
        .refreshable { await viewModel.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await viewModel.load() } }
        }
        .sheet(item: $planChoice) { SharePlanSheet(plans: $0.plans) }
        .alert("Couldn't set the reminder", isPresented: Binding(
            get: { viewModel.reminderProblem != nil },
            set: { if !$0 { viewModel.reminderProblem = nil } }
        ), presenting: viewModel.reminderProblem) { _ in
            Button("OK") {}
        } message: { problem in
            Text(problem.message)
        }
    }

    private var safetySection: some View {
        Section("Before you go") {
            Group {
                Label("Go about an hour before low tide, and head back as the water rises.", systemImage: "clock")
                Label("Rocks are slippery. Wear closed shoes with good grip.", systemImage: "shoe")
                Label("Big waves can come in even at low tide. Never turn your back on the ocean.", systemImage: "water.waves")
                Label("Look, don't take. State rules protect tide pool wildlife.", systemImage: "hand.raised")
            }
            .font(.subheadline)
        }
    }

    private func failureSection(_ failure: LoadFailure) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label { Text(failure.title) } icon: { Image(systemName: failure.symbolName) }
                    .font(.headline)
                Text(failure.message)
                    .foregroundStyle(.secondary)
                Button("Try Again") { Task { await viewModel.refresh() } }
            }
        }
    }

    @ViewBuilder
    private func sections(for plan: TidePoolPlannerViewModel.Plan) -> some View {
        Section {
            if plan.soon.isEmpty {
                Text("No low tide uncovers the pools in daylight.")
                    .foregroundStyle(.secondary)
            }
            ForEach(plan.soon) { row(for: $0) }
        } header: {
            Text("Next 7 days")
        } footer: {
            if viewModel.showsSafety {
                VStack(alignment: .leading, spacing: 4) {
                    if plan.alertsAreUnverified {
                        Label("Couldn't check for current alerts.", systemImage: "wifi.slash")
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("plannerUnverified")
                    }
                    Text("Rip current risk is only forecast a day or two ahead, and new alerts can be issued at any time.")
                }
            }
        }
        safetySection
        ForEach(plan.later) { month in
            Section {
                ForEach(month.times) { row(for: $0) }
            } header: {
                Text(Format.month(month.id))
            } footer: {
                Text("Only the tide is known this far ahead. Check waves, weather and rip current risk closer to the day.")
            }
        }
    }

    private func row(for time: TidePoolTime) -> some View {
        TidePoolTimeRow(time: time, hasReminder: viewModel.hasReminder(time), canRemind: viewModel.canRemind(time),
                        canShare: viewModel.showsSharing) {
            Task { await viewModel.toggleReminder(time) }
        } share: {
            planChoice = PlanChoice(plans: [viewModel.planToShare(time)])
        }
    }
}

private struct TidePoolTimeRow: View {
    let time: TidePoolTime
    let hasReminder: Bool
    let canRemind: Bool
    let canShare: Bool
    let toggleReminder: () -> Void
    let share: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            details
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("plannerTime.\(PacificTime.dayStamp(time.low.time))")
            if let score = time.conditions?.score { scoreLabel(score) }
            HStack(spacing: 0) {
                if canRemind { reminderButton }
                if canShare { shareButton }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Format.weekdayAndDate(time.low.time))
                .font(.headline)
            Text(verbatim: "\(Format.time(time.low.time)) · \(Format.height(time.low.heightMeters))")
                .font(.subheadline)
            if time.isVeryLow {
                Label("Very low tide", systemImage: "star.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.green)
            }
            if let conditions = time.conditions {
                Group {
                    if let waves = conditions.waveHeightMeters {
                        Text("Waves \(Format.height(waves))")
                    } else {
                        Text("Wave forecast unavailable")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                if conditions.isLimitedBySafety { warning(Text("Not recommended for safety")) }
                ForEach(conditions.alerts) { warning(Text($0.title)) }
                if conditions.ripCurrentRisk == .high { warning(Text("High rip current risk")) }
            } else {
                Text("Conditions not known yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if time.isNearSunset { warning(Text("Sunset is at \(Format.time(time.sunset))")) }
        }
    }

    private func warning(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "exclamationmark.triangle.fill") }
            .font(.subheadline)
            .foregroundStyle(.orange)
    }

    private func scoreLabel(_ score: Int) -> some View {
        let rating = ScoreRating(score)
        return VStack(spacing: 0) {
            Text(score, format: .number)
                .font(.title2.bold())
            Text(rating.label)
                .font(.caption)
        }
        .foregroundStyle(rating.color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(score) out of 100, \(Text(rating.label))"))
    }

    private var shareButton: some View {
        Button(action: share) {
            Image(systemName: "square.and.arrow.up")
                .imageScale(.large)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Share a plan for \(Format.weekdayAndDate(time.low.time))"))
        .accessibilityIdentifier("plannerShare.\(PacificTime.dayStamp(time.low.time))")
    }

    private var reminderButton: some View {
        Button(action: toggleReminder) {
            Image(systemName: hasReminder ? "bell.fill" : "bell")
                .imageScale(.large)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(hasReminder
            ? Text("Remove the reminder for \(Format.weekdayAndDate(time.low.time))")
            : Text("Remind me the day before \(Format.weekdayAndDate(time.low.time))"))
        .accessibilityIdentifier("plannerReminder.\(PacificTime.dayStamp(time.low.time))")
    }
}
