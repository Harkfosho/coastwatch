import CoastwatchCore
import Foundation
import Observation

@MainActor
@Observable
final class QuakesViewModel {
    enum DisplayMode: String, CaseIterable, Identifiable {
        case list, map
        var id: Self { self }
        var label: LocalizedStringResource { self == .list ? "List" : "Map" }
    }

    enum MagnitudeFilter: Double, CaseIterable, Identifiable {
        case two = 2, three = 3, four = 4
        var id: Self { self }
        var label: LocalizedStringResource { "M\(Int(rawValue))+" }
    }

    enum TimeWindow: CaseIterable, Identifiable {
        case day, week
        var id: Self { self }
        var seconds: TimeInterval { self == .day ? 86_400 : 7 * 86_400 }
        var label: LocalizedStringResource { self == .day ? "Past 24 hours" : "Past 7 days" }
    }

    var displayMode: DisplayMode = .list
    var magnitudeFilter: MagnitudeFilter = .two
    var timeWindow: TimeWindow = .week
    var selectedQuake: Quake?
    private(set) var state: LoadState<Cached<[Quake]>> = .idle

    private let repository: any QuakeRepository
    private let clock: any DateProviding
    let query: QuakeQuery

    init(repository: any QuakeRepository, clock: any DateProviding, query: QuakeQuery = .sanDiegoRegion) {
        self.repository = repository
        self.clock = clock
        self.query = query
    }

    var now: Date { clock.now() }

    func loadIfNeeded() async {
        guard state.isIdle else { return }
        state = .loading
        await load(policy: .returnCacheElseLoad)
    }

    func refresh() async {
        await load(policy: .reloadIgnoringCache)
    }

    func retry() async {
        state = .loading
        await load(policy: .reloadIgnoringCache)
    }

    private func load(policy: RefreshPolicy) async {
        do {
            state = .loaded(try await repository.quakes(matching: query, policy: policy))
        } catch {
            // Keep showing what we have on a failed pull-to-refresh.
            if state.value == nil { state = .failed(LoadFailure(error)) }
        }
    }

    /// Newest first, filtered by magnitude and time window.
    var visibleQuakes: [Quake] {
        let cutoff = now.addingTimeInterval(-timeWindow.seconds)
        return (state.value?.value ?? []).filter { $0.magnitude >= magnitudeFilter.rawValue && $0.time >= cutoff }
    }

    var largestQuake: Quake? { visibleQuakes.max { $0.magnitude < $1.magnitude } }

    func distanceKilometers(_ quake: Quake) -> Double {
        quake.coordinate.distanceKilometers(to: query.center)
    }

    var freshness: LocalizedStringResource? {
        freshnessText(fetchedAt: state.value?.fetchedAt, isStale: state.value?.origin == .staleCache)
    }
}
