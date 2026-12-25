import AppIntents
import CoastwatchCore
import Foundation

/// "When's the next tide at La Jolla Shores?"
struct NextTideIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Tide"
    static let description = IntentDescription("Tells you the next high or low tide at a San Diego beach.")

    @Parameter(title: "Beach")
    var beach: BeachEntity

    init() {}
    init(beach: BeachEntity) { self.beach = beach }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let place = beach.beach else { throw IntentError.unknownBeach }
        let services = CoastwatchServices.live()
        let now = services.clock.now()
        let forecast = try await services.tides.tides(for: place.tideStation, startingOn: now, policy: .returnCacheElseLoad).value
        guard let next = forecast.nextExtreme(after: now) else {
            return .result(dialog: "There's no tide prediction for \(place.name) right now.")
        }
        let time = Format.time(next.time)
        let height = Format.height(next.heightMeters)
        switch next.kind {
        case .high: return .result(dialog: "The next high tide at \(place.name) is at \(time), \(height).")
        case .low: return .result(dialog: "The next low tide at \(place.name) is at \(time), \(height).")
        }
    }
}

/// "When's the best time to go to the beach?"
struct BestBeachTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Best Beach Time"
    static let description = IntentDescription("Finds today's best window at a beach, based on tide, waves, wind and daylight.")

    @Parameter(title: "Beach")
    var beach: BeachEntity

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let place = beach.beach else { throw IntentError.unknownBeach }
        let flags = FeatureFlagResolver.shared
        guard flags.isEnabled(.beachWindowScore) else {
            return .result(dialog: "Beach scores are turned off in Coastwatch.")
        }
        let services = CoastwatchServices.live()
        let activity = flags.isEnabled(.activityModes) ? ActivityStore.stored(in: AppGroup.userDefaults) : .walk
        let report = await services.forecast.report(for: place, activity: activity,
                                                    includesSafety: flags.isEnabled(.safetyAlerts))
        let now = services.clock.now()
        // Said before the time, so nobody hears only the good news.
        if let warning = report.spokenWarning(at: now) {
            if let window = BeachWindowScorer().bestWindow(in: report.scores, notBefore: now) {
                return .result(dialog: "\(warning) The best time at \(place.name) today is \(Format.timeRange(window.start, window.end)), scoring \(window.averageScore) out of 100.")
            }
            return .result(dialog: "\(warning) There's no great window left at \(place.name) today.")
        }
        if let window = BeachWindowScorer().bestWindow(in: report.scores, notBefore: now) {
            return .result(dialog: "The best time at \(place.name) today is \(Format.timeRange(window.start, window.end)), scoring \(window.averageScore) out of 100.")
        }
        if case .failure(let failure) = report.weather {
            AppLog.intents.error("Best time intent failed: \(failure.detail, privacy: .public)")
            throw IntentError.dataUnavailable
        }
        return .result(dialog: "There's no great window left at \(place.name) today.")
    }
}

extension BeachReport {
    /// The alert in effect, high rip current risk, or that alerts couldn't be checked, as a sentence.
    func spokenWarning(at now: Date) -> String? {
        if let alert = alerts(notEndedBy: now).first(where: { $0.start <= now }) {
            return String(localized: "Heads up: \(String(localized: alert.title)) in effect.")
        }
        if ripCurrentRisk(at: now) == .high {
            return String(localized: "Heads up: high rip current risk today.")
        }
        if alertsAreUnverified {
            return String(localized: "I couldn't check for weather alerts.")
        }
        return nil
    }
}

/// "Any earthquakes near San Diego?"
struct NearbyQuakesIntent: AppIntent {
    static let title: LocalizedStringResource = "Nearby Earthquakes"
    static let description = IntentDescription("Summarizes earthquakes of magnitude 2.5 or more near San Diego in the past 24 hours.")

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard FeatureFlagResolver.shared.isEnabled(.quakesTab) else {
            return .result(dialog: "Earthquakes are turned off in Coastwatch.")
        }
        let services = CoastwatchServices.live()
        let now = services.clock.now()
        let recent = try await services.quakes.quakes(matching: .sanDiegoRegion, policy: .returnCacheElseLoad).value
            .filter { $0.magnitude >= 2.5 && now.timeIntervalSince($0.time) <= 86_400 }
        guard let largest = recent.max(by: { $0.magnitude < $1.magnitude }) else {
            return .result(dialog: "No earthquakes of magnitude 2.5 or more near San Diego in the past 24 hours.")
        }
        return .result(dialog: "\(recent.count) earthquakes of magnitude 2.5 or more near San Diego in the past 24 hours. The largest was magnitude \(Format.magnitude(largest.magnitude)), \(largest.place).")
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case unknownBeach
    case dataUnavailable

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unknownBeach: "Coastwatch doesn't know that beach."
        case .dataUnavailable: "Coastwatch couldn't get conditions right now. Try again later."
        }
    }
}

struct CoastwatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextTideIntent(),
            phrases: [
                "Next tide at \(\.$beach) in \(.applicationName)",
                "When's the next tide in \(.applicationName)",
            ],
            shortTitle: "Next Tide",
            systemImageName: "water.waves"
        )
        AppShortcut(
            intent: BestBeachTimeIntent(),
            phrases: [
                "Best beach time at \(\.$beach) in \(.applicationName)",
                "When should I go to the beach with \(.applicationName)",
            ],
            shortTitle: "Best Beach Time",
            systemImageName: "sun.max"
        )
        AppShortcut(
            intent: NearbyQuakesIntent(),
            phrases: [
                "Any earthquakes nearby in \(.applicationName)",
                "Show recent earthquakes in \(.applicationName)",
            ],
            shortTitle: "Nearby Earthquakes",
            systemImageName: "waveform.path.ecg"
        )
    }
}
