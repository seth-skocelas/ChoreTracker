import XCTest

/// Drives the real UI end to end: launch (scene creation) -> home list ->
/// selected chore list -> add a chore event -> save -> back to home.
final class ChoreTrackerUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    func testLaunchAndAddChoreEvent() throws {
        let app = XCUIApplication(bundleIdentifier: "com.SJS.ChoreTracker")
        app.launch()

        // Home screen: the scene delegate must have built the window and shown MainVC.
        let homeBar = app.navigationBars["MyChoreTracker"]
        XCTAssertTrue(homeBar.waitForExistence(timeout: 15), "home screen never appeared")
        XCTAssertTrue(app.buttons["Most Recent"].waitForExistence(timeout: 5))

        let homeCells = app.tables.cells
        XCTAssertTrue(homeCells.firstMatch.waitForExistence(timeout: 5), "no seeded chore types")

        // Sort by name so the first row is deterministic.
        app.buttons["Chore Name"].tap()

        // Open the first chore type -> SelectedChoreVC (its own sort control says "Oldest").
        homeCells.firstMatch.tap()
        XCTAssertTrue(app.buttons["Oldest"].waitForExistence(timeout: 5), "selected chore list never appeared")

        // Add a chore event for that type.
        app.navigationBars.buttons["Add"].tap()
        let detailsBar = app.navigationBars["Add/Edit Chore"]
        XCTAssertTrue(detailsBar.waitForExistence(timeout: 5), "add chore screen never appeared")

        let notes = app.textViews.firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 5), "notes field missing")
        notes.tap()
        notes.typeText("UI test entry")

        app.buttons["Save Chore"].tap()

        // Back on the selected chore list with the new event rendered.
        XCTAssertTrue(app.buttons["Oldest"].waitForExistence(timeout: 5), "did not return to the chore list")
        XCTAssertTrue(app.staticTexts["a moment ago"].waitForExistence(timeout: 5), "saved event not listed")

        // Back to home, where the same type now shows the recent entry instead of "No Entries".
        tapBack(app: app)
        XCTAssertTrue(homeBar.waitForExistence(timeout: 5), "did not return home")
        XCTAssertTrue(app.staticTexts["a moment ago"].waitForExistence(timeout: 5), "home list did not refresh")
    }

    /// Home-screen quick action: long-press the icon, choose "Add Completed Chore",
    /// and confirm the app opens straight into the add screen (scene shortcutItem path).
    func testQuickActionOpensAddScreen() throws {
        let app = XCUIApplication(bundleIdentifier: "com.SJS.ChoreTracker")
        app.terminate()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["MyChoreTracker"]
        XCTAssertTrue(icon.waitForExistence(timeout: 20), "app icon not on the home screen")
        icon.press(forDuration: 1.5)

        let labelPredicate = NSPredicate(format: "label == 'Add Completed Chore'")
        let buttonItem = springboard.buttons.matching(labelPredicate).firstMatch
        if buttonItem.waitForExistence(timeout: 8) {
            buttonItem.tap()
        } else {
            let anyItem = springboard.descendants(matching: .any)
                .matching(NSPredicate(format: "label == 'Add Completed Chore' OR value == 'Add Completed Chore'"))
                .firstMatch
            if !anyItem.waitForExistence(timeout: 5) {
                let dump = springboard.buttons.allElementsBoundByIndex.map { $0.label }.prefix(40)
                XCTFail("quick action not found in the icon menu; visible buttons: \(dump)")
            }
            anyItem.tap()
        }

        XCTAssertTrue(app.navigationBars["Add/Edit Chore"].waitForExistence(timeout: 20),
                      "quick action did not open the add chore screen")
    }

    private func tapBack(app: XCUIApplication) {
        let bar = app.navigationBars.firstMatch
        for label in ["MyChoreTracker", "Back", " "] where bar.buttons[label].exists {
            bar.buttons[label].tap()
            return
        }
        let labels = bar.buttons.allElementsBoundByIndex.map { $0.label }
        XCTFail("no back button found in nav bar; labels were \(labels)")
    }
}