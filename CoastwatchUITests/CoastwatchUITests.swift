import XCTest

/// Runs against recorded API data with the clock frozen at noon on 6 Dec 2026 (`-ui-testing`),
/// so results are identical on every machine and need no network.
@MainActor
final class CoastwatchUITests: XCTestCase {
    private var app = XCUIApplication()

    private func launch(_ extraArguments: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["-ui-testing"] + extraArguments
        app.launch()
    }

    func testBeachDetailShowsTidesScoreAndConditions() {
        launch()
        openBeach("la-jolla-shores")

        XCTAssertTrue(element("nextTide").waitForExistence(timeout: 10))
        XCTAssertTrue(element("bestWindow").exists)
        XCTAssertTrue(element("tideChart").exists)
        XCTAssertTrue(app.staticTexts["Conditions now"].exists)
    }

    func testBeachDetailShowsTheNextSevenDays() {
        launch()
        openBeach("la-jolla-shores")

        let days = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'outlook.'"))
        XCTAssertTrue(element("outlook.20261207").waitForExistence(timeout: 10))
        XCTAssertTrue(element("outlook.20261213").exists)
        XCTAssertEqual(days.count, 7)
    }

    func testFavoritingMovesBeachIntoFavoritesSection() {
        launch()
        XCTAssertFalse(app.staticTexts["Favorites"].exists)

        let star = app.buttons["favorite.coronado"]
        scrollTo(star)
        star.tap()
        let favorites = app.staticTexts["Favorites"]
        for _ in 0..<8 where !favorites.exists { app.swipeDown() }

        XCTAssertTrue(favorites.waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["favorite.coronado"].label, "Remove Coronado from favorites")
    }

    func testSortByDistancePutsNearestBeachFirst() {
        launch() // UI-test location is next to Imperial Beach.
        app.buttons["nearestButton"].tap()

        XCTAssertTrue(app.staticTexts["Nearest first"].waitForExistence(timeout: 5))
        let firstRow = app.collectionViews.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'beachRow.'")).firstMatch
        XCTAssertEqual(firstRow.identifier, "beachRow.imperial-beach")
    }

    func testFilteringShowsOnlyMatchingBeaches() {
        launch()
        XCTAssertTrue(app.buttons["bestBeach.1"].waitForExistence(timeout: 10))
        app.buttons["filterMenu"].tap()
        app.buttons["Tide pools"].firstMatch.tap()

        let rows = app.collectionViews.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'beachRow.'"))
        XCTAssertTrue(app.buttons["beachRow.ocean-beach"].waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 3)
    }

    func testTidePoolPlannerSetsAReminder() {
        launch()
        let planner = app.buttons["tidePoolPlanner"]
        scrollTo(planner)
        planner.tap()
        XCTAssertTrue(app.navigationBars["Tide pool planner"].waitForExistence(timeout: 5))
        XCTAssertTrue(element("plannerBeach").exists)

        let bell = app.buttons["plannerReminder.20261221"]
        swipeUp(to: bell)
        XCTAssertTrue(bell.label.hasPrefix("Remind me the day before"))
        bell.tap()
        let isSet = NSPredicate(format: "label BEGINSWITH 'Remove the reminder'")
        wait(for: [expectation(for: isSet, evaluatedWith: bell)], timeout: 5)
    }

    func testTidePoolPlannerHiddenWhenFlagIsOff() {
        launch(["-flag.tidePoolPlanner", "NO"])
        XCTAssertTrue(app.buttons["bestBeach.1"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["tidePoolPlanner"].exists)
    }

    func testSharingAPlanOpensTheShareSheet() {
        launch()
        openBeach("la-jolla-shores")
        let share = app.buttons["sharePlanButton"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()
        XCTAssertTrue(element("planCard").waitForExistence(timeout: 5))
        XCTAssertTrue(element("planCard").label.contains("La Jolla Shores"))
        app.buttons["planDay"].tap()
        app.buttons["Tue, Dec 8"].firstMatch.tap()
        let changed = NSPredicate(format: "label CONTAINS 'Tue, Dec 8'")
        wait(for: [expectation(for: changed, evaluatedWith: element("planCard"))], timeout: 5)
        app.buttons["shareCardButton"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15))
    }

    func testPlannerSharesALowTide() {
        launch()
        let planner = app.buttons["tidePoolPlanner"]
        scrollTo(planner)
        planner.tap()
        let share = app.buttons["plannerShare.20261221"]
        XCTAssertTrue(element("plannerBeach").waitForExistence(timeout: 5))
        swipeUp(to: share)
        share.tap()
        XCTAssertTrue(element("planCard").waitForExistence(timeout: 5))
        XCTAssertTrue(element("planCard").label.contains("Only the tide is known this far ahead."))
    }

    func testSharingHiddenWhenFlagIsOff() {
        launch(["-flag.planSharing", "NO"])
        openBeach("la-jolla-shores")
        XCTAssertTrue(element("nextTide").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["sharePlanButton"].exists)
    }

    func testQuakesListOpensDetail() {
        launch()
        app.tabBars.buttons["Quakes"].tap()

        XCTAssertTrue(element("quakeSummary").waitForExistence(timeout: 5))
        let firstQuake = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quakeRow.'")).firstMatch
        XCTAssertTrue(firstQuake.exists)
        firstQuake.tap()

        XCTAssertTrue(app.navigationBars["Earthquake"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Magnitude"].exists)
    }

    func testQuakesTabHiddenWhenFlagIsOff() {
        launch(["-flag.quakesTab", "NO"])

        XCTAssertTrue(app.tabBars.buttons["Beaches"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.buttons["Quakes"].exists)
    }

    func testTurningOffScoreFlagRemovesScoreCard() {
        launch()
        app.tabBars.buttons["Settings"].tap()
        turnOff(app.switches["flag.beachWindowScore"])

        app.tabBars.buttons["Beaches"].tap()
        openBeach("la-jolla-shores")
        XCTAssertTrue(element("tideChart").waitForExistence(timeout: 10))
        XCTAssertFalse(element("beachScoreCard").exists)
    }

    func testBestTodayOpensTheTopBeach() {
        launch()
        let top = app.buttons["bestBeach.1"]
        XCTAssertTrue(top.waitForExistence(timeout: 10))
        top.tap()
        XCTAssertTrue(element("beachDetail").waitForExistence(timeout: 5))
    }

    func testChoosingAnActivityKeepsItForTheNextBeach() {
        launch()
        openBeach("la-jolla-shores")
        XCTAssertTrue(element("safetyCard").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["activity.walk"].isSelected)

        app.buttons["activity.swim"].tap()
        XCTAssertTrue(app.buttons["activity.swim"].isSelected)

        app.navigationBars.buttons.firstMatch.tap()
        openBeach("coronado")
        XCTAssertTrue(app.buttons["activity.swim"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["activity.swim"].isSelected)
    }

    func testSpanishLocalization() {
        launch(["-AppleLanguages", "(es)", "-AppleLocale", "es_MX"])

        XCTAssertTrue(app.tabBars.buttons["Playas"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Sismos"].exists)
        openBeach("la-jolla-shores")
        XCTAssertTrue(app.staticTexts["Condiciones ahora"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["activity.swim"].label, "Nadar")
    }

    /// Taps a beach row and waits for its detail screen. A tap that lands while a tab
    /// switch is still animating can be dropped, so it waits for the row to be hittable
    /// and taps once more if the detail screen hasn't appeared.
    private func openBeach(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons["beachRow.\(id)"]
        scrollTo(row)
        let hittable = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: row)
        wait(for: [hittable], timeout: 5)
        row.tap()
        let detail = element("beachDetail")
        if !detail.waitForExistence(timeout: 3), row.isHittable {
            row.tap()
        }
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "Beach detail for \(id) did not open", file: file, line: line)
    }

    /// The list only creates rows near the screen, so scroll until this one can be tapped.
    private func scrollTo(_ target: XCUIElement) {
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: 5))
        // Wait for the ranking, which moves the rows below it when it arrives.
        _ = app.buttons["bestBeach.1"].waitForExistence(timeout: 5)
        swipeUp(to: target)
    }

    /// Stops checking once the target can be tapped: on a slow machine each check can take
    /// over ten seconds, and repeating them gives the accessibility queries more chances to fail.
    private func swipeUp(to target: XCUIElement) {
        for _ in 0..<8 {
            if target.exists && target.isHittable { return }
            app.swipeUp()
        }
    }

    /// Turns a switch off and confirms it changed. Like a row tap, a switch tap that lands while
    /// the tab switch is still settling can be dropped, so it taps once more if the switch is still on.
    /// Slow machines can take seconds to report a tap that did land, and a second tap would undo it.
    private func turnOff(_ toggle: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(toggle.waitForExistence(timeout: 3), file: file, line: line)
        let off = NSPredicate(format: "value == '0'")
        toggle.switches.firstMatch.tap()
        if XCTWaiter.wait(for: [expectation(for: off, evaluatedWith: toggle)], timeout: 10) != .completed,
           toggle.value as? String == "1" {
            toggle.switches.firstMatch.tap()
        }
        wait(for: [expectation(for: off, evaluatedWith: toggle)], timeout: 10)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }
}
