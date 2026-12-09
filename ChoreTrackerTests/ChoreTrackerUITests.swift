import XCTest

/// Bundle id of the app under test, so these tests follow
/// PRODUCT_BUNDLE_IDENTIFIER instead of a literal that goes stale when the
/// identifier is changed (for example to test on a device).
///
/// `Scripts/run-ui-tests.sh` exports CHORE_APP_BUNDLE_ID from the built app,
/// which is the authoritative value. If the test bundle was injected into the
/// app host, its Info.plist is read instead; the XCTest runner wrapper reports
/// its own id, so that value is ignored in favour of the default below.
private func appBundleID() -> String {
    if let override = ProcessInfo.processInfo.environment["CHORE_APP_BUNDLE_ID"],
       !override.isEmpty {
        return override
    }
    let hostBundle = Bundle(for: ChoreTrackerUITests.self).bundleURL
        .deletingLastPathComponent()   // PlugIns
        .deletingLastPathComponent()   // app bundle, or the xctrunner wrapper
    guard
        !hostBundle.lastPathComponent.hasSuffix("-Runner.app"),
        let data = try? Data(contentsOf: hostBundle.appendingPathComponent("Info.plist")),
        let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
        let identifier = info["CFBundleIdentifier"] as? String,
        !identifier.isEmpty,
        !identifier.hasSuffix(".xctrunner")
    else {
        return "com.SJS.ChoreTrackerTest"
    }
    return identifier
}

/// Drives the real UI end to end: launch (scene creation) -> home list ->
/// selected chore list -> add a chore event -> save -> back to home.
final class ChoreTrackerUITests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    func testLaunchAndAddChoreEvent() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.launch()

        // Home screen: the scene delegate must have built the window and shown MainVC.
        let homeBar = app.navigationBars["MyChoreTracker"]
        XCTAssertTrue(homeBar.waitForExistence(timeout: 15), "home screen never appeared")
        XCTAssertTrue(app.buttons["Sort"].waitForExistence(timeout: 5), "sort control missing")

        let homeCells = app.tables.cells
        XCTAssertTrue(homeCells.firstMatch.waitForExistence(timeout: 5), "no seeded chore types")

        // Sort by name via the nav-bar sort menu so the first row is deterministic.
        app.buttons["Sort"].tap()
        let namePredicate = NSPredicate(format: "label == 'Name'")
        let nameItem = app.cells.matching(namePredicate).firstMatch
        let nameButton = app.buttons.matching(namePredicate).firstMatch
        if nameItem.waitForExistence(timeout: 5) {
            nameItem.tap()
        } else {
            XCTAssertTrue(nameButton.waitForExistence(timeout: 5), "sort menu never showed the Name item")
            nameButton.tap()
        }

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
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["MyChoreTracker"]
        // SpringBoard's accessibility tree can lag while the app is still coming out of the
        // foreground, so poll for a laid-out, hittable icon. Do NOT press .home here: when the
        // home screen is already showing, that advances to the next page and the icon leaves
        // the screen (frame x > width, not hittable).
        var iconReady = false
        for _ in 0..<4 {
            if icon.waitForExistence(timeout: 15) && icon.isHittable {
                iconReady = true
                break
            }
            usleep(2_500_000)
        }
        if !iconReady {
            let frames = springboard.icons.allElementsBoundByIndex.map { ($0.label, $0.frame) }
            XCTFail("app icon not on the home screen; icons: \(frames.prefix(12))")
        }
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