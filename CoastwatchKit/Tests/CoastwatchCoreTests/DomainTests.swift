@testable import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@Suite("BeachWindowScorer")
struct BeachWindowScorerTests {
    let scorer = BeachWindowScorer()

    private func hour(_ time: String, tide: Double? = 1, waves: Double? = 0.5, wind: Double? = 5, daylight: Bool = true) -> HourlyConditions {
        HourlyConditions(time: pacific(time), tideHeightMeters: tide, waveHeightMeters: waves, wavePeriodSeconds: 10,
                         windSpeedKph: wind, airTemperatureCelsius: 18, waterTemperatureCelsius: 16, isDaylight: daylight)
    }

    @Test("Calm, light-wind, lowest-tide daylight hour scores 100")
    func perfectHour() {
        let scores = scorer.score([hour("2026-12-06 10:00", tide: 0), hour("2026-12-06 11:00", tide: 1.5)])
        #expect(scores[0].value == 100)
        #expect(scores[0].factors == [.lowTide, .calmWaves, .lightWind])
        #expect(scores[1].factors.contains(.highTide))
    }

    @Test("Night hours score zero and are marked dark")
    func nightIsZero() {
        let scores = scorer.score([hour("2026-12-06 22:00", daylight: false)])
        #expect(scores == [HourScore(time: pacific("2026-12-06 22:00"), value: 0, factors: [.dark])])
    }

    @Test("Big waves and strong wind pull the score down", arguments: [
        (waves: 2.0, wind: 35.0, expected: 0),
        (waves: 1.3, wind: 22.5, expected: 50),
    ])
    func roughConditions(waves: Double, wind: Double, expected: Int) {
        // Single hour: tide range is flat, so tide contributes 0.5 at weight 0.3.
        let scores = scorer.score([hour("2026-12-06 12:00", tide: 1, waves: waves, wind: wind)])
        let tidePart = 0.3 * 0.5
        let rest = 0.4 * BeachWindowScorerTests.descend(waves, 0.6, 2.0) + 0.3 * BeachWindowScorerTests.descend(wind, 10, 35)
        #expect(scores[0].value == Int(((tidePart + rest) * 100).rounded()))
        if expected == 0 { #expect(scores[0].factors.isSuperset(of: [.bigWaves, .strongWind])) }
    }

    @Test("Missing wave data renormalises weights; tide alone is not scored")
    func missingInputs() {
        let windOnly = scorer.score([hour("2026-12-06 12:00", tide: nil, waves: nil, wind: 5)])
        #expect(windOnly.first?.value == 100)
        let tideOnly = scorer.score([hour("2026-12-06 12:00", tide: 1, waves: nil, wind: nil)])
        #expect(tideOnly.isEmpty)
    }

    @Test("Best window is the highest-average run of consecutive good hours")
    func bestWindow() {
        let scores = [
            HourScore(time: pacific("2026-12-06 08:00"), value: 70, factors: [.calmWaves]),
            HourScore(time: pacific("2026-12-06 09:00"), value: 72, factors: [.calmWaves]),
            HourScore(time: pacific("2026-12-06 10:00"), value: 40, factors: []),
            HourScore(time: pacific("2026-12-06 13:00"), value: 90, factors: [.lowTide, .lightWind]),
            HourScore(time: pacific("2026-12-06 14:00"), value: 86, factors: [.lowTide]),
            HourScore(time: pacific("2026-12-06 15:00"), value: 10, factors: []),
        ]
        let window = scorer.bestWindow(in: scores)
        #expect(window == BeachWindow(start: pacific("2026-12-06 13:00"), end: pacific("2026-12-06 15:00"),
                                      averageScore: 88, peakScore: 90, highlights: [.lowTide, .lightWind]))
    }

    @Test("A gap in hours breaks a run, and nothing good means no window")
    func gapsAndEmpty() {
        let gappy = [
            HourScore(time: pacific("2026-12-06 08:00"), value: 80, factors: []),
            HourScore(time: pacific("2026-12-06 10:00"), value: 80, factors: []),
        ]
        #expect(scorer.bestWindow(in: gappy)?.end == pacific("2026-12-06 09:00"))
        #expect(scorer.bestWindow(in: [HourScore(time: pacific("2026-12-06 08:00"), value: 59, factors: [])]) == nil)
    }

    @Test("notBefore skips windows that have already ended")
    func notBefore() {
        let scores = [
            HourScore(time: pacific("2026-12-06 08:00"), value: 95, factors: []),
            HourScore(time: pacific("2026-12-06 14:00"), value: 65, factors: []),
        ]
        #expect(scorer.bestWindow(in: scores, notBefore: pacific("2026-12-06 12:00"))?.start == pacific("2026-12-06 14:00"))
    }

    static func descend(_ value: Double, _ best: Double, _ worst: Double) -> Double {
        min(1, max(0, (worst - value) / (worst - best)))
    }
}

@Suite("BeachForecastService")
struct BeachForecastServiceTests {
    @Test("Combines all sources into 24 scored hours with a best window")
    func fullReport() async throws {
        let services = Fixtures.services()
        let report = await services.forecast.report(for: BeachCatalog.defaultBeach)

        #expect(report.conditions.count == 24)
        #expect(report.conditions.allSatisfy { $0.tideHeightMeters != nil && $0.waveHeightMeters != nil && $0.windSpeedKph != nil })
        #expect(report.scores.count == 24)
        #expect(report.scores.filter { $0.factors.contains(.dark) }.count >= 12)
        #expect(report.sunTimes?.sunset == pacific("2026-12-06 16:42"))
        #expect(report.isShowingStaleData == false)
        #expect(report.oldestFetch == Fixtures.referenceDate)
        let window = try #require(report.bestWindow)
        #expect(window.start >= pacific("2026-12-06 06:00"))
        #expect(window.end <= pacific("2026-12-06 17:00"))
    }

    @Test("A marine outage still yields tides and a wind-based score")
    func partialFailure() async throws {
        let http = StubHTTPClient { request in
            if request.url?.host() == "marine-api.open-meteo.com" { throw URLError(.notConnectedToInternet) }
            return try Fixtures.data(named: FixtureHTTPClient.fixtureName(for: request.url!))
        }
        let services = CoastwatchServices(http: http, cache: InMemoryCacheStore(), clock: FixedDateProvider(Fixtures.referenceDate))
        let report = await services.forecast.report(for: BeachCatalog.defaultBeach)

        #expect((try? report.tides.get()) != nil)
        #expect(report.marine == .failure(LoadFailure(kind: .offline, detail: URLError(.notConnectedToInternet).localizedDescription)))
        #expect(report.conditions.allSatisfy { $0.waveHeightMeters == nil })
        #expect(!report.scores.isEmpty)
    }

    @Test("Daylight uses sunrise and sunset, with a fallback when unknown")
    func daylight() {
        let sun = SunTimes(sunrise: pacific("2026-12-06 06:37"), sunset: pacific("2026-12-06 16:42"))
        #expect(BeachReport.isDaylight(pacific("2026-12-06 06:00"), sun: sun) == false)
        #expect(BeachReport.isDaylight(pacific("2026-12-06 07:00"), sun: sun) == true)
        #expect(BeachReport.isDaylight(pacific("2026-12-06 16:00"), sun: sun) == true)
        #expect(BeachReport.isDaylight(pacific("2026-12-06 17:00"), sun: sun) == false)
        #expect(BeachReport.isDaylight(pacific("2026-12-06 12:00"), sun: nil) == true)
        #expect(BeachReport.isDaylight(pacific("2026-12-06 20:00"), sun: nil) == false)
    }
}

@Suite("Tide forecast")
struct TideForecastTests {
    let forecast = TideForecast(
        stationID: "x",
        points: [TidePoint(time: pacific("2026-12-06 10:00"), heightMeters: 1.0),
                 TidePoint(time: pacific("2026-12-06 11:00"), heightMeters: 2.0)],
        extremes: [TideExtreme(time: pacific("2026-12-06 09:00"), heightMeters: 0.5, kind: .low),
                   TideExtreme(time: pacific("2026-12-06 15:00"), heightMeters: 2.2, kind: .high)]
    )

    @Test("Interpolates between hourly points and refuses to extrapolate")
    func interpolation() {
        #expect(forecast.height(at: pacific("2026-12-06 10:30")) == 1.5)
        #expect(forecast.height(at: pacific("2026-12-06 11:00")) == 2.0)
        #expect(forecast.height(at: pacific("2026-12-06 09:59")) == nil)
        #expect(forecast.height(at: pacific("2026-12-06 11:01")) == nil)
    }

    @Test("Finds the next high or low")
    func nextExtreme() {
        #expect(forecast.nextExtreme(after: pacific("2026-12-06 10:00"))?.kind == .high)
        #expect(forecast.nextExtreme(.low, after: pacific("2026-12-06 10:00")) == nil)
    }

    @Test("Pacific timestamps parse in local time, across formats")
    func parsing() {
        let noaa = PacificTime.parseLocalTimestamp("2026-12-06 14:04")
        let iso = PacificTime.parseLocalTimestamp("2026-12-06T14:04")
        #expect(noaa == iso)
        #expect(noaa == Date(timeIntervalSince1970: 1_796_594_640)) // 22:04 UTC
        #expect(PacificTime.parseLocalTimestamp("garbage") == nil)
        #expect(PacificTime.dayStamp(pacific("2026-12-06 23:59")) == "20261206")
        #expect(PacificTime.hours(ofDayContaining: pacific("2026-03-08 12:00")).count == 23) // DST starts
    }
}

@Suite("Quake alerts")
struct QuakeAlertEvaluatorTests {
    let now = pacific("2026-12-06 12:00")
    let evaluator = QuakeAlertEvaluator()

    private func quake(_ id: String, mag: Double, km: Double, hoursAgo: Double) -> Quake {
        // Move due north from San Diego; one degree of latitude is ~111.2 km.
        Quake(id: id, magnitude: mag, place: id, time: now.addingTimeInterval(-hoursAgo * 3_600),
              coordinate: Coordinate(latitude: Coordinate.sanDiego.latitude + km / 111.2, longitude: Coordinate.sanDiego.longitude),
              depthKilometers: 5, detailURL: nil)
    }

    @Test("Alerts only for strong, close, recent, unseen quakes, largest first")
    func rules() {
        let settings = QuakeAlertSettings(isEnabled: true, minimumMagnitude: 4, radiusKilometers: 100)
        let quakes = [
            quake("ok-small", mag: 4.1, km: 20, hoursAgo: 1),
            quake("ok-big", mag: 5.2, km: 90, hoursAgo: 2),
            quake("too-weak", mag: 3.9, km: 10, hoursAgo: 1),
            quake("too-far", mag: 6, km: 120, hoursAgo: 1),
            quake("too-old", mag: 6, km: 10, hoursAgo: 7),
            quake("seen", mag: 6, km: 10, hoursAgo: 1),
        ]
        let alerts = evaluator.quakesToAlert(quakes, settings: settings, center: .sanDiego, alreadyNotified: ["seen"], now: now)
        #expect(alerts.map(\.id) == ["ok-big", "ok-small"])
    }

    @Test("Disabled settings never alert, and output is capped")
    func disabledAndCapped() {
        let many = (0..<10).map { quake("q\($0)", mag: 5, km: 10, hoursAgo: 1) }
        #expect(evaluator.quakesToAlert(many, settings: QuakeAlertSettings(isEnabled: false), center: .sanDiego, alreadyNotified: [], now: now).isEmpty)
        #expect(evaluator.quakesToAlert(many, settings: QuakeAlertSettings(isEnabled: true), center: .sanDiego, alreadyNotified: [], now: now).count == 3)
    }

    @Test("Notified IDs persist and are capped")
    func preferences() throws {
        let defaults = try #require(UserDefaults(suiteName: "test.alerts.\(UUID().uuidString)"))
        let preferences = QuakeAlertPreferences(defaults: defaults)
        #expect(preferences.settings == QuakeAlertSettings())
        preferences.settings = QuakeAlertSettings(isEnabled: true, minimumMagnitude: 3, radiusKilometers: 50)
        #expect(preferences.settings.radiusKilometers == 50)
        preferences.markNotified(["a", "b"])
        preferences.markNotified(["b", "c"])
        #expect(preferences.notifiedIDs == ["a", "b", "c"])
        preferences.markNotified((0..<300).map { "id\($0)" })
        #expect(preferences.notifiedIDs.count == 200)
    }
}

@Suite("Low-tide alerts")
struct LowTideAlertEvaluatorTests {
    let now = pacific("2026-12-06 08:00")
    let evaluator = LowTideAlertEvaluator()
    let sun = [
        SunTimes(sunrise: pacific("2026-12-06 06:37"), sunset: pacific("2026-12-06 16:42")),
        SunTimes(sunrise: pacific("2026-12-07 06:38"), sunset: pacific("2026-12-07 16:42")),
    ]
    let settings = LowTideAlertSettings(isEnabled: true, thresholdMeters: -0.15, beachID: BeachCatalog.defaultBeach.id)

    private func low(_ time: String, _ height: Double) -> TideExtreme {
        TideExtreme(time: pacific(time), heightMeters: height, kind: .low)
    }

    private func forecast(_ extremes: [TideExtreme]) -> TideForecast {
        TideForecast(stationID: "test", points: [], extremes: extremes)
    }

    @Test("Alerts only for upcoming daylight lows at or below the threshold, within 24 hours")
    func rules() {
        let tides = forecast([
            low("2026-12-06 07:30", -0.4),  // already passed
            low("2026-12-06 15:10", -0.2),  // ok
            low("2026-12-06 15:20", -0.15), // ok: exactly at the threshold
            TideExtreme(time: pacific("2026-12-06 15:30"), heightMeters: -0.3, kind: .high), // not a low
            low("2026-12-06 16:50", -0.5),  // after sunset
            low("2026-12-07 03:00", -0.5),  // before sunrise
            low("2026-12-07 07:50", -0.3),  // ok, 23h50m ahead
            low("2026-12-07 08:10", -0.3),  // more than 24 hours ahead
            low("2026-12-06 10:00", 0.1),   // not low enough
        ])
        let alerts = evaluator.alerts(tides: tides, sunTimes: sun, settings: settings, alreadyNotified: [], now: now)
        #expect(alerts.map(\.low.time) == [pacific("2026-12-06 15:10"), pacific("2026-12-06 15:20"), pacific("2026-12-07 07:50")])
        #expect(alerts.allSatisfy { $0.beach == BeachCatalog.defaultBeach })
    }

    @Test("Already-notified lows, disabled settings and missing sun times never alert")
    func suppressed() {
        let tides = forecast([low("2026-12-06 15:10", -0.3)])
        let first = evaluator.alerts(tides: tides, sunTimes: sun, settings: settings, alreadyNotified: [], now: now)
        #expect(first.count == 1)
        let ids = Set(first.map(\.id))
        #expect(evaluator.alerts(tides: tides, sunTimes: sun, settings: settings, alreadyNotified: ids, now: now).isEmpty)
        var off = settings
        off.isEnabled = false
        #expect(evaluator.alerts(tides: tides, sunTimes: sun, settings: off, alreadyNotified: [], now: now).isEmpty)
        #expect(evaluator.alerts(tides: tides, sunTimes: [], settings: settings, alreadyNotified: [], now: now).isEmpty)
    }

    @Test("Alert IDs depend on the beach and the low's time")
    func ids() {
        let item = low("2026-12-06 15:10", -0.3)
        let other = BeachCatalog.all.first { $0 != BeachCatalog.defaultBeach }!
        #expect(LowTideAlert(beach: BeachCatalog.defaultBeach, low: item).id != LowTideAlert(beach: other, low: item).id)
        #expect(LowTideAlert(beach: other, low: item).id == LowTideAlert(beach: other, low: item).id)
    }

    @Test("Preferences persist, fall back to the default beach, and cap remembered IDs")
    func preferences() throws {
        let defaults = try #require(UserDefaults(suiteName: "test.lowtide.\(UUID().uuidString)"))
        let preferences = LowTideAlertPreferences(defaults: defaults)
        #expect(preferences.settings == LowTideAlertSettings())
        preferences.settings = LowTideAlertSettings(isEnabled: true, thresholdMeters: -0.3, beachID: "no-such-beach")
        #expect(preferences.settings.thresholdMeters == -0.3)
        #expect(preferences.settings.beach == BeachCatalog.defaultBeach)
        preferences.markNotified(["a", "b"])
        preferences.markNotified(["b", "c"])
        #expect(preferences.notifiedIDs == ["a", "b", "c"])
        preferences.markNotified((0..<300).map { "id\($0)" })
        #expect(preferences.notifiedIDs.count == 100)
    }
}

@Suite("Feature flags")
@MainActor
struct FeatureFlagTests {
    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "test.flags.\(UUID().uuidString)"))
    }

    @Test("Source defaults apply, unknown flags fall back to on")
    func sourceDefaults() throws {
        let resolver = FeatureFlagResolver(source: StaticFeatureFlagSource([.quakesTab: false]), defaults: try defaults())
        #expect(resolver.isEnabled(.quakesTab) == false)
        #expect(resolver.isEnabled(.beachWindowScore) == true)
    }

    @Test("Overrides win, can be cleared, and string launch arguments are understood")
    func overrides() throws {
        let defaults = try defaults()
        let store = FeatureFlagStore(resolver: FeatureFlagResolver(source: StaticFeatureFlagSource([:]), defaults: defaults))
        store.setOverride(false, for: .nearestBeach)
        #expect(store.isEnabled(.nearestBeach) == false)
        #expect(store.isOverridden(.nearestBeach))
        store.resetAll()
        #expect(store.isEnabled(.nearestBeach) == true)
        #expect(!store.isOverridden(.nearestBeach))

        defaults.set("NO", forKey: FeatureFlag.quakesTab.overrideKey)
        #expect(FeatureFlagResolver(source: StaticFeatureFlagSource([:]), defaults: defaults).isEnabled(.quakesTab) == false)
    }

    @Test("Bundled JSON source ignores unknown keys and survives a missing file")
    func bundledSource() throws {
        let url = makeTemporaryDirectory().appendingPathExtension("json")
        try Data(#"{"quakesTab": false, "mystery": true}"#.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(BundledFeatureFlagSource(url: url).defaultValues() == [.quakesTab: false])
        #expect(BundledFeatureFlagSource(url: nil).defaultValues().isEmpty)
    }
}

@Suite("Beach catalog")
struct BeachCatalogTests {
    @Test("Sorting by distance puts the nearest beach first")
    func nearest() {
        let nearImperial = Coordinate(latitude: 32.58, longitude: -117.12)
        #expect(BeachCatalog.sortedByDistance(from: nearImperial).first?.id == "imperial-beach")
        let nearTorrey = Coordinate(latitude: 32.92, longitude: -117.24)
        #expect(BeachCatalog.sortedByDistance(from: nearTorrey).first?.id == "torrey-pines")
    }

    @Test("Haversine distance is accurate to within a kilometre")
    func distance() {
        let la = Coordinate(latitude: 34.0522, longitude: -118.2437)
        #expect(abs(Coordinate.sanDiego.distanceKilometers(to: la) - 179) < 1)
    }

    @Test("The catalog runs north to south along the San Diego County coast")
    func catalogOrder() {
        let latitudes = BeachCatalog.all.map(\.coordinate.latitude)
        #expect(latitudes == latitudes.sorted(by: >))
        #expect(BeachCatalog.all.allSatisfy { Coordinate.sanDiego.distanceKilometers(to: $0.coordinate) < 65 })
    }

    @Test("Dogs count as allowed only where an official rule says so")
    func dogs() throws {
        #expect(try #require(BeachCatalog.beach(id: "del-mar")).has(.dogs))
        #expect(!(try #require(BeachCatalog.beach(id: "torrey-pines")).has(.dogs)))
        #expect(!(try #require(BeachCatalog.beach(id: "moonlight")).has(.dogs)))
        #expect(!(try #require(BeachCatalog.beach(id: "swamis")).has(.dogs)))
        #expect(try #require(BeachCatalog.beach(id: "tide-beach")).amenities.dogs == .leashedNorthOfStairs)
    }

    @Test("Every beach has a unique ID and the favourite fallback is La Jolla Shores")
    @MainActor
    func favorites() throws {
        #expect(Set(BeachCatalog.all.map(\.id)).count == BeachCatalog.all.count)
        let defaults = try #require(UserDefaults(suiteName: "test.favs.\(UUID().uuidString)"))
        #expect(FavoritesStore.preferredBeach(in: defaults).id == "la-jolla-shores")
        let store = FavoritesStore(defaults: defaults)
        store.toggle(BeachCatalog.beach(id: "coronado")!)
        store.toggle(BeachCatalog.beach(id: "windansea")!)
        #expect(FavoritesStore.preferredBeach(in: defaults).id == "windansea")
        store.toggle(BeachCatalog.beach(id: "windansea")!)
        #expect(FavoritesStore(defaults: defaults).ids == ["coronado"])
    }
}

@Suite("Compass points")
struct CompassPointTests {
    @Test("Bearings round to the nearest of 16 points", arguments: [
        (0.0, CompassPoint.n), (11.24, .n), (11.25, .nne), (90, .e), (247.5, .wsw),
        (270, .w), (348.74, .nnw), (348.75, .n), (360, .n), (-90, .w), (725, .n),
    ])
    func rounding(degrees: Double, expected: CompassPoint) {
        #expect(CompassPoint(degrees: degrees) == expected)
    }

    @Test("Non-finite bearings have no point")
    func nonFinite() {
        #expect(CompassPoint(degrees: .nan) == nil)
        #expect(CompassPoint(degrees: .infinity) == nil)
    }

    @Test("Each point's centre bearing maps back to itself")
    func roundTrip() {
        for point in CompassPoint.allCases {
            #expect(CompassPoint(degrees: point.degrees) == point)
        }
    }

    @Test("Forecast hours carry swell into the conditions")
    func conditionsCarrySwell() {
        let day = pacific("2026-12-06 00:00")
        let marine = MarineForecast(hours: [MarineHour(time: pacific("2026-12-06 09:00"), waveHeightMeters: 1, wavePeriodSeconds: 9,
                                                      waveDirectionDegrees: 260, waterTemperatureCelsius: 16,
                                                      swellHeightMeters: 0.9, swellPeriodSeconds: 12, swellDirectionDegrees: 275)])
        let report = BeachReport(beach: BeachCatalog.defaultBeach, day: day,
                                 tides: .failure(LoadFailure(kind: .offline, detail: "test")),
                                 marine: .success(Cached(value: marine, fetchedAt: day, origin: .network)),
                                 weather: .failure(LoadFailure(kind: .offline, detail: "test")))
        let nine = report.conditions(at: pacific("2026-12-06 09:30"))
        #expect(nine?.waveDirectionDegrees == 260)
        #expect(nine?.swellHeightMeters == 0.9)
        #expect(nine?.swellPeriodSeconds == 12)
        #expect(nine?.swellDirectionDegrees == 275)
    }
}

@Suite("Beach switcher")
struct BeachSwitcherTests {
    let all = BeachCatalog.all

    @Test("With no favourites, the arrows cycle through every beach and wrap at both ends")
    func cyclesAll() {
        #expect(BeachSwitcher.step(from: all[0].id, direction: .next, favorites: []) == all[1])
        #expect(BeachSwitcher.step(from: all.last!.id, direction: .next, favorites: []) == all[0])
        #expect(BeachSwitcher.step(from: all[0].id, direction: .previous, favorites: []) == all.last!)
    }

    @Test("With favourites, only favourites are visited, in catalog order")
    func cyclesFavorites() {
        let favorites: Set<String> = [all[5].id, all[2].id]
        #expect(BeachSwitcher.rotation(favorites: favorites) == [all[2], all[5]])
        #expect(BeachSwitcher.step(from: all[2].id, direction: .next, favorites: favorites) == all[5])
        #expect(BeachSwitcher.step(from: all[5].id, direction: .next, favorites: favorites) == all[2])
        #expect(BeachSwitcher.step(from: all[2].id, direction: .previous, favorites: favorites) == all[5])
    }

    @Test("A stored beach that is gone or no longer a favourite falls back to the first in the rotation")
    func staleStoredBeach() {
        let favorites: Set<String> = [all[3].id, all[4].id]
        #expect(BeachSwitcher.current(storedID: "no-such-beach", favorites: []) == all[0])
        #expect(BeachSwitcher.current(storedID: all[0].id, favorites: favorites) == all[3])
        #expect(BeachSwitcher.current(storedID: nil, favorites: favorites) == all[3])
        #expect(BeachSwitcher.step(from: "no-such-beach", direction: .next, favorites: favorites) == all[4])
    }

    @Test("Moving saves the new beach in shared defaults")
    func persists() throws {
        let defaults = try #require(UserDefaults(suiteName: "test.switcher.\(UUID().uuidString)"))
        #expect(BeachSwitcher.stored(in: defaults) == all[0])
        #expect(BeachSwitcher.move(.next, in: defaults) == all[1])
        #expect(BeachSwitcher.move(.next, in: defaults) == all[2])
        #expect(BeachSwitcher.stored(in: defaults) == all[2])
        #expect(BeachSwitcher.move(.previous, in: defaults) == all[1])
    }
}
