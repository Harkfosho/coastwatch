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
        app.buttons["beachRow.la-jolla-shores"].tap()

        XCTAssertTrue(element("nextTide").waitForExistence(timeout: 5))
        XCTAssertTrue(element("bestWindow").exists)
        XCTAssertTrue(element("tideChart").exists)
        XCTAssertTrue(app.staticTexts["Conditions now"].exists)
    }

    func testFavoritingMovesBeachIntoFavoritesSection() {
        launch()
        XCTAssertFalse(app.staticTexts["Favorites"].exists)

        app.buttons["favorite.coronado"].tap()

        XCTAssertTrue(app.staticTexts["Favorites"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["favorite.coronado"].label, "Remove Coronado from favorites")
    }

    func testSortByDistancePutsNearestBeachFirst() {
        launch() // UI-test location is next to Imperial Beach.
        app.buttons["nearestButton"].tap()

        XCTAssertTrue(app.staticTexts["Nearest first"].waitForExistence(timeout: 5))
        let firstRow = app.collectionViews.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'beachRow.'")).firstMatch
        XCTAssertEqual(firstRow.identifier, "beachRow.imperial-beach")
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
        let toggle = app.switches["flag.beachWindowScore"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        toggle.switches.firstMatch.tap()

        app.tabBars.buttons["Beaches"].tap()
        app.buttons["beachRow.la-jolla-shores"].tap()
        XCTAssertTrue(element("tideChart").waitForExistence(timeout: 5))
        XCTAssertFalse(element("beachScoreCard").exists)
    }

    func testSpanishLocalization() {
        launch(["-AppleLanguages", "(es)", "-AppleLocale", "es_MX"])

        XCTAssertTrue(app.tabBars.buttons["Playas"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Sismos"].exists)
        app.buttons["beachRow.la-jolla-shores"].tap()
        XCTAssertTrue(app.staticTexts["Condiciones ahora"].waitForExistence(timeout: 5))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }
}
