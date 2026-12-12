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

    /// Phase 4 acceptance: the model migration is verified against an existing store. The app
    /// itself runs the check when launched with `--debug-migration-check` (debug builds only):
    /// it seeds a temporary store with the original model version, reopens it with the current
    /// model, and reports PASS/FAIL on screen. The real store is never touched.
    func testStoreMigrationCheck() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }

        app.launchArguments = ["--debug-migration-check"]
        app.launch()

        let result = app.staticTexts["migrationResult"]
        XCTAssertTrue(result.waitForExistence(timeout: 10), "migration check screen never appeared")

        // The check runs off the main thread; wait for it to report instead of reading "Running…".
        let reported = app.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH 'Migration check'"))
            .firstMatch
        guard reported.waitForExistence(timeout: 30) else {
            XCTFail("migration check never reported; labels were \(app.staticTexts.allElementsBoundByIndex.prefix(12).map { $0.label })")
            return
        }
        XCTAssertEqual(reported.label, "Migration check passed",
                       "migration check failed; on-screen detail was \(app.staticTexts.allElementsBoundByIndex.map { $0.label })")
    }

    /// The summary screen: reachable from the home screen's chart button, with a week/month
    /// toggle that re-renders the overview for the chosen window.
    func testSummaryScreen() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        let summaryButton = app.buttons["Summary"]
        XCTAssertTrue(summaryButton.waitForExistence(timeout: 15), "summary button missing from the home screen")
        summaryButton.tap()

        XCTAssertTrue(app.navigationBars["Summary"].waitForExistence(timeout: 5),
                      "summary screen never appeared")

        // The period persists between launches, so the screen may reopen on whichever segment
        // was last used; set Week explicitly before asserting on it.
        let weekSegment = app.segmentedControls.buttons
            .matching(NSPredicate(format: "label == 'Week'"))
            .firstMatch
        XCTAssertTrue(weekSegment.waitForExistence(timeout: 5), "week/month toggle missing")
        weekSegment.tap()

        // Week overview first (the seeded/tested store may or may not hold entries — the
        // overview line exists either way), then toggle to Month.
        let weekOverview = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS 'this week'"))
            .firstMatch
        XCTAssertTrue(weekOverview.waitForExistence(timeout: 5), "week overview never appeared")

        let monthSegment = app.segmentedControls.buttons
            .matching(NSPredicate(format: "label == 'Month'"))
            .firstMatch
        XCTAssertTrue(monthSegment.waitForExistence(timeout: 5), "week/month toggle missing")
        monthSegment.tap()

        let monthOverview = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS 'this month'"))
            .firstMatch
        XCTAssertTrue(monthOverview.waitForExistence(timeout: 5), "month overview never appeared")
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