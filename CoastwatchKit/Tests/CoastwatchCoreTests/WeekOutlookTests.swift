@testable import CoastwatchCore
import CoastwatchFixtures
import Foundation
import Testing

@Suite("Week outlook")
struct WeekOutlookTests {
    /// Fixtures for `activity`, with chosen alerts, surf zone periods and marine or weather data swapped in.
    private func report(
        _ activity: BeachActivity = .swim, alerts: [HazardAlert] = [], periods: [SurfZoneForecast.Period] = [],
        marine: MarineForecast? = nil, weather: WeatherForecast? = nil
    ) async -> BeachReport {
        let base = await Fixtures.services().forecast.report(for: BeachCatalog.defaultBeach)
        func loaded<V: Sendable>(_ value: V) -> Result<Cached<V>, LoadFailure> {
            .success(Cached(value: value, fetchedAt: base.day, origin: .network))
        }
        return BeachReport(
            beach: base.beach, day: base.day, tides: base.tides,
            marine: marine.map(loaded) ?? base.marine, weather: weather.map(loaded) ?? base.weather,
            alerts: loaded(alerts), surfZone: loaded(SurfZoneForecast(issuedAt: base.day, periods: periods)),
            activity: activity
        )
    }

    /// Every hour from 6 to 13 Dec, with waves decided per day of the month.
    private func marine(_ waves: (Int) -> Double?) -> MarineForecast {
        MarineForecast(hours: (6...13).flatMap { day in
            PacificTime.hours(ofDayContaining: pacific("2026-12-\(day) 12:00")).map {
                MarineHour(time: $0, waveHeightMeters: waves(day), wavePeriodSeconds: 8, waveDirectionDegrees: 270, waterTemperatureCelsius: 20)
            }
        })
    }

    private func alert(_ event: String, from start: String, to end: String) -> HazardAlert {
        HazardAlert(id: event + start, event: event, severity: "Moderate", start: pacific(start), end: pacific(end), details: "", instruction: nil)
    }

    @Test("Covers the seven days after today, each with its own daylight window", arguments: BeachActivity.allCases)
    func sevenDays(_ activity: BeachActivity) async {
        let week = await report(activity).weekOutlook()
        #expect(week.map(\.day) == (7...13).map { pacific("2026-12-\($0) 00:00") })
        for day in week {
            #expect(day.score != nil)
            #expect(day.waveHeightMeters != nil)
            #expect(day.highTemperatureCelsius != nil)
            if let window = day.bestWindow {
                #expect(PacificTime.calendar.isDate(window.start, inSameDayAs: day.day))
                #expect(window.end <= day.day.addingTimeInterval(17 * 3_600))
            }
        }
    }

    @Test("Days are calendar days across a daylight-saving change")
    func daylightSaving() {
        let missing = LoadFailure(kind: .offline, detail: "")
        let report = BeachReport(beach: BeachCatalog.defaultBeach, day: pacific("2026-10-30 12:00"),
                                 tides: .failure(missing), marine: .failure(missing), weather: .failure(missing))
        #expect(report.weekOutlook().map(\.day) == ["10-31", "11-01", "11-02", "11-03", "11-04", "11-05", "11-06"].map { pacific("2026-\($0) 00:00") })
    }

    @Test("The best day has the highest score, and the earlier day wins a tie")
    func bestDay() async {
        let week = await report(marine: marine { [9, 11].contains($0) ? 0.4 : 1.3 }).weekOutlook()
        #expect(week.best?.day == pacific("2026-12-09 00:00"))
        #expect(await report(marine: marine { _ in 3 }).weekOutlook().best == nil)
    }

    @Test("An alert limits only the days it covers, and is listed on them")
    func alerts() async {
        // Ends before sunrise on the 10th.
        let surf = alert("High Surf Advisory", from: "2026-12-08 04:00", to: "2026-12-10 04:00")
        let week = await report(alerts: [surf], marine: marine { _ in 0.4 }).weekOutlook()
        let affected = week.filter { !$0.alerts.isEmpty }
        #expect(affected.map(\.day) == [pacific("2026-12-08 00:00"), pacific("2026-12-09 00:00")])
        #expect(affected.allSatisfy { $0.isLimitedBySafety && $0.bestWindow == nil && ($0.score ?? 100) <= 30 })
        #expect(week.filter { $0.alerts.isEmpty }.allSatisfy { !$0.isLimitedBySafety && $0.bestWindow != nil })
    }

    @Test("A day partly under an advisory keeps its window but is never the best day")
    func partlyLimited() async {
        let surf = alert("High Surf Advisory", from: "2026-12-09 04:00", to: "2026-12-09 12:00")
        let week = await report(alerts: [surf], marine: marine { $0 == 9 ? 0.4 : 1.0 }).weekOutlook()
        #expect(week[2].bestWindow?.start == pacific("2026-12-09 12:00"))
        #expect(week[2].hasSafetyLimit && !week[2].isLimitedBySafety)
        #expect((week[2].score ?? 0) > (week.best?.score ?? 100))
        #expect(week.best != nil && week.best?.day != week[2].day)
    }

    @Test("A watch is listed without limiting the day, once per event")
    func watch() async throws {
        let watches = ["08:00", "13:00"].map { alert("High Surf Watch", from: "2026-12-09 \($0)", to: "2026-12-09 16:00") }
        let day = try #require(await report(alerts: watches, marine: marine { _ in 0.4 }).weekOutlook().first { !$0.alerts.isEmpty })
        #expect(day.alerts.count == 1)
        #expect(day.bestWindow != nil)
    }

    @Test("Rip current risk is unknown, not low, on days the forecast doesn't reach")
    func ripCurrents() async {
        let tomorrow = pacific("2026-12-07 00:00")
        let week = await report(periods: [.init(firstDay: tomorrow, lastDay: tomorrow, ripCurrentRisk: .high)],
                                marine: marine { _ in 0.4 }).weekOutlook()
        #expect(week.map(\.ripCurrentRisk) == [.high] + Array(repeating: nil, count: 6))
        #expect(week[0].isLimitedBySafety)
        #expect(!week[1].isLimitedBySafety)
    }

    @Test("A day without waves isn't scored for swimming, and isn't the best day")
    func missingDay() async {
        let week = await report(marine: marine { $0 == 12 ? nil : 1.0 }).weekOutlook()
        #expect(week[5].score == nil)
        #expect(week[5].waveHeightMeters == nil)
        #expect(week[5].bestWindow == nil)
        #expect(week.filter { $0.score == nil }.count == 1)
    }

    @Test("Rain rules out its own day and, for water activities, the three after it", arguments: [BeachActivity.walk, .swim])
    func runoff(_ activity: BeachActivity) async throws {
        // Rain in the night of the 8th, with the calmest water on the 9th.
        let base = await Fixtures.services().forecast.report(for: BeachCatalog.defaultBeach)
        let recorded = try base.weather.get().value
        let rain = WeatherForecast(hours: recorded.hours.map {
            WeatherHour(time: $0.time, airTemperatureCelsius: $0.airTemperatureCelsius, windSpeedKph: 5,
                        rainChancePercent: $0.time == pacific("2026-12-08 02:00") ? 80 : 0)
        }, sunTimes: recorded.sunTimes)
        let week = await report(activity, marine: marine { $0 == 9 ? 0.4 : 1.0 }, weather: rain).weekOutlook()
        #expect(week.map(\.mayHaveRunoff) == (activity == .swim ? [false, true, true, true, true, false, false] : Array(repeating: false, count: 7)))
        #expect(week.best?.day == pacific(activity == .swim ? "2026-12-07 00:00" : "2026-12-09 00:00"))
    }

    @Test("Rain is the highest daylight chance, ignoring the night")
    func rain() async {
        let hours = PacificTime.hours(ofDayContaining: pacific("2026-12-07 12:00")).enumerated().map { index, time in
            WeatherHour(time: time, airTemperatureCelsius: 18, windSpeedKph: 5, rainChancePercent: index == 3 ? 90 : index == 12 ? 40 : 10)
        }
        let sun = SunTimes(sunrise: pacific("2026-12-07 06:38"), sunset: pacific("2026-12-07 16:42"))
        let week = await report(weather: WeatherForecast(hours: hours, sunTimes: [sun])).weekOutlook()
        #expect(week[0].rainChancePercent == 40)
        #expect(week[1].rainChancePercent == nil)
    }
}
