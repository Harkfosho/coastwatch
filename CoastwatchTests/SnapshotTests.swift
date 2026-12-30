@testable import Coastwatch
import CoastwatchCore
import CoastwatchFixtures
import Foundation
import SnapshotTesting
import SwiftUI
import Testing
import UIKit

/// Main screens in light/dark at default and accessibility Dynamic Type, from fixtures with a frozen clock.
/// References live in `SnapshotReferences/` (outside the synced test group). Recorded on
/// `SnapshotConfig.device`. Re-record with `SNAPSHOT_RECORD=1 scripts/test.sh` (record mode fails every test on purpose).
@MainActor
@Suite(.snapshots(record: SnapshotConfig.record))
struct ScreenSnapshotTests {
    struct Variant: CustomTestStringConvertible, Sendable {
        let name: String
        let style: UIUserInterfaceStyle
        let size: DynamicTypeSize

        var testDescription: String { name }

        static let all = [
            Variant(name: "light-default", style: .light, size: .large),
            Variant(name: "dark-default", style: .dark, size: .large),
            Variant(name: "light-ax5", style: .light, size: .accessibility5),
            Variant(name: "dark-ax5", style: .dark, size: .accessibility5),
        ]
    }

    @Test("Beach list", arguments: Variant.all)
    func beachList(_ variant: Variant) async throws {
        try SnapshotConfig.requirePinnedDevice()
        let environment = AppEnvironment.uiTesting()
        let viewModel = BeachListViewModel(favorites: environment.favorites, flags: environment.flags, location: environment.location,
                                           activities: environment.activities, service: environment.services.forecast,
                                           clock: environment.services.clock)
        await viewModel.loadRanking()
        check(BeachListView(viewModel: viewModel), variant)
    }

    @Test("Beach detail", arguments: Variant.all)
    func beachDetail(_ variant: Variant) async throws {
        try SnapshotConfig.requirePinnedDevice()
        let environment = AppEnvironment.uiTesting()
        let viewModel = BeachDetailViewModel(beach: BeachCatalog.defaultBeach, service: environment.services.forecast,
                                             flags: environment.flags, activities: environment.activities,
                                             clock: environment.services.clock)
        await viewModel.loadIfNeeded()
        check(NavigationStack { BeachDetailView(viewModel: viewModel, favorites: environment.favorites) }, variant)
    }

    /// A swim week on the recorded data, with a High Surf Advisory from the 8th to the 9th and rain on the 11th.
    @Test("Week outlook", arguments: Variant.all)
    func weekOutlook(_ variant: Variant) async throws {
        try SnapshotConfig.requirePinnedDevice()
        let base = await Fixtures.services().forecast.report(for: BeachCatalog.defaultBeach)
        let advisory = HazardAlert(id: "surf", event: "High Surf Advisory", severity: "Minor",
                                   start: pacific("2026-12-08 04:00"), end: pacific("2026-12-09 16:00"), details: "", instruction: nil)
        let weather = try base.weather.get()
        let rainy = WeatherForecast(hours: weather.value.hours.map { hour in
            let isRainy = PacificTime.dayStamp(hour.time) == "20261211"
            return WeatherHour(time: hour.time, airTemperatureCelsius: hour.airTemperatureCelsius, windSpeedKph: hour.windSpeedKph,
                               uvIndex: hour.uvIndex, rainChancePercent: isRainy ? 70 : hour.rainChancePercent)
        }, sunTimes: weather.value.sunTimes)
        let report = BeachReport(
            beach: base.beach, day: base.day, tides: base.tides, marine: base.marine,
            weather: .success(Cached(value: rainy, fetchedAt: weather.fetchedAt, origin: weather.origin)),
            alerts: .success(Cached(value: [advisory], fetchedAt: base.day, origin: .network)),
            surfZone: base.surfZone, activity: .swim
        )
        let days = report.weekOutlook()
        check(ScrollView {
            WeekOutlookCard(days: days, bestDay: days.best, showsSafety: true, alertsAreUnverified: false)
                .padding()
        }.background(Color(.systemGroupedBackground)), variant)
    }

    @Test("Tide pool planner", arguments: Variant.all)
    func tidePoolPlanner(_ variant: Variant) async throws {
        try SnapshotConfig.requirePinnedDevice()
        let environment = AppEnvironment.uiTesting()
        let viewModel = TidePoolPlannerViewModel(service: environment.services.forecast, tides: environment.services.tides,
                                                 flags: environment.flags, favorites: environment.favorites,
                                                 reminders: environment.tidePoolReminders, clock: environment.services.clock)
        await viewModel.load()
        check(NavigationStack { TidePoolPlannerView(viewModel: viewModel) }, variant)
    }

    /// A walk on the recorded data, with an old copy of a High Surf Advisory.
    @Test("Shared plan", arguments: Variant.all)
    func sharedPlan(_ variant: Variant) async throws {
        try SnapshotConfig.requirePinnedDevice()
        let environment = AppEnvironment.uiTesting()
        let service = environment.services.forecast
        let report = await service.report(for: BeachCatalog.defaultBeach, activity: .walk)
        let advisory = HazardAlert(id: "surf", event: "High Surf Advisory", severity: "Minor",
                                   start: Fixtures.referenceDate, end: nil, details: "", instruction: nil)
        let warned = BeachReport(beach: report.beach, day: report.day, tides: report.tides, marine: report.marine, weather: report.weather,
                                 alerts: .success(Cached(value: [advisory], fetchedAt: report.day, origin: .staleCache)),
                                 surfZone: report.surfZone)
        check(SharePlanSheet(plans: warned.plans(now: Fixtures.referenceDate)), variant)
    }

    @Test("Quakes", arguments: Variant.all)
    func quakes(_ variant: Variant) async throws {
        try SnapshotConfig.requirePinnedDevice()
        let environment = AppEnvironment.uiTesting()
        let viewModel = QuakesViewModel(repository: environment.services.quakes, clock: environment.services.clock)
        await viewModel.loadIfNeeded()
        check(QuakesView(viewModel: viewModel), variant)
    }

    @Test("Settings", arguments: Variant.all)
    func settings(_ variant: Variant) throws {
        try SnapshotConfig.requirePinnedDevice()
        let environment = AppEnvironment.uiTesting()
        let viewModel = SettingsViewModel(
            flags: environment.flags, cache: environment.services.cache, preferences: environment.alertPreferences,
            lowTidePreferences: environment.lowTidePreferences,
            notifications: environment.notifications, alertRefresh: environment.alertRefresh
        )
        check(SettingsView(viewModel: viewModel), variant)
    }

    private func check(_ view: some View, _ variant: Variant,
                       fileID: StaticString = #fileID, file: StaticString = #filePath, testName: String = #function,
                       line: UInt = #line, column: UInt = #column) {
        // Charts ignore SwiftUI's timeZone environment and use TimeZone.current; pin the process
        // to Tokyo so a device-clock axis fails on every host, not only CI.
        let previousZone = NSTimeZone.default
        NSTimeZone.default = SnapshotConfig.foreignTimeZone
        defer { NSTimeZone.default = previousZone }
        let host = UIHostingController(rootView: view
            .environment(\.dynamicTypeSize, variant.size)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.timeZone, SnapshotConfig.foreignTimeZone)
            .environment(\.calendar, SnapshotConfig.foreignCalendar))
        host.overrideUserInterfaceStyle = variant.style
        let traits = UITraitCollection { $0.userInterfaceStyle = variant.style }
        let failure = verifySnapshot(
            of: host,
            as: .image(on: .iPhone13Pro, perceptualPrecision: 0.98, traits: traits),
            named: variant.name,
            snapshotDirectory: SnapshotConfig.referenceDirectory(testFile: file),
            // "beachList(_:)" would name the files "beachList-_"; keep just "beachList".
            fileID: fileID, file: file, testName: String(testName.prefix { $0 != "(" }), line: line, column: column
        )
        if let failure {
            Issue.record(Comment(rawValue: failure),
                         sourceLocation: SourceLocation(fileID: "\(fileID)", filePath: "\(file)", line: Int(line), column: Int(column)))
        }
    }
}

enum SnapshotConfig {
    /// Rendering differs slightly between simulator models, so references are tied to one.
    static let device = "iPhone 18 Pro Max"

    static let foreignTimeZone: TimeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    static var foreignCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = foreignTimeZone
        return calendar
    }

    /// `<repo>/SnapshotReferences`, found from this file's path at build time.
    static func referenceDirectory(testFile: StaticString) -> String {
        URL(filePath: "\(testFile)").deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "SnapshotReferences", directoryHint: .isDirectory).path(percentEncoded: false)
    }

    static var record: SnapshotTestingConfiguration.Record {
        ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1" ? .all : .missing
    }

    /// Fails clearly instead of comparing against references from another device.
    static func requirePinnedDevice() throws {
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]
        // Parallel test runs use clones named "Clone 1 of iPhone 18 Pro Max".
        let matches = name == device || name?.hasSuffix(" of \(device)") == true
        try #require(matches, "Snapshot references are recorded on \(device), not \(name ?? "unknown"). Run scripts/test.sh, which uses \(device).")
    }
}
