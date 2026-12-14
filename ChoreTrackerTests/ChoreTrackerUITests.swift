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

    /// Phase 5 acceptance: export → wipe → import restores the same data. The app runs the
    /// check when launched with `--debug-backup-roundtrip` (debug builds only): it exports the
    /// live store to JSON, wipes the store, and imports the backup back through the same code
    /// the Import button uses. The import is atomic, so a failure cannot leave the store
    /// half-wiped.
    func testBackupRoundtripCheck() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }

        app.launchArguments = ["--debug-backup-roundtrip"]
        app.launch()

        let result = app.staticTexts["backupResult"]
        XCTAssertTrue(result.waitForExistence(timeout: 10), "backup round-trip screen never appeared")

        // The check waits for the store's async load before fetching; wait for the report
        // instead of reading "Running…".
        let reported = app.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH 'Backup round-trip'"))
            .firstMatch
        guard reported.waitForExistence(timeout: 60) else {
            XCTFail("backup round-trip never reported; labels were \(app.staticTexts.allElementsBoundByIndex.prefix(12).map { $0.label })")
            return
        }
        XCTAssertEqual(reported.label, "Backup round-trip passed",
                       "backup round-trip failed; on-screen detail was \(app.staticTexts.allElementsBoundByIndex.map { $0.label })")
    }

    /// Dark-mode launch: `--debug-appearance=dark` (debug builds only) overrides the window's
    /// user interface style, so the core flow can be exercised in dark without touching the
    /// simulator's appearance. These assertions prove every screen still renders and responds
    /// in dark; the pixel-level colour checks live in the screenshot verification pass.
    func testDarkModeLaunch() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }

        app.launchArguments = ["--debug-appearance=dark"]
        app.launch()

        let homeBar = app.navigationBars["MyChoreTracker"]
        XCTAssertTrue(homeBar.waitForExistence(timeout: 15), "home screen never appeared in dark mode")
        XCTAssertTrue(app.tables.cells.firstMatch.waitForExistence(timeout: 5), "chore list never appeared in dark mode")

        app.tables.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["Oldest"].waitForExistence(timeout: 5), "selected chore list never appeared in dark mode")

        app.navigationBars.buttons["Add"].tap()
        XCTAssertTrue(app.navigationBars["Add/Edit Chore"].waitForExistence(timeout: 5), "editor sheet never appeared in dark mode")

        app.navigationBars["Add/Edit Chore"].buttons["Done"].tap()
        XCTAssertTrue(waitUntilHittable(app.buttons["Oldest"]), "Done did not dismiss the editor in dark mode")
    }

    /// The Manage Chores sheet: add a chore type, see it in the list, delete it again through
    /// the row's action sheet, and close with one tap on Done. Also proves the Backup section's
    /// two action rows are present — the export/import flows themselves need the share sheet
    /// and document picker, which the round-trip harness covers end to end.
    func testManageChoresAddAndDelete() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        XCTAssertTrue(app.navigationBars["MyChoreTracker"].waitForExistence(timeout: 15), "home screen never appeared")
        app.buttons["Manage"].tap()
        XCTAssertTrue(app.navigationBars["Manage Chores"].waitForExistence(timeout: 5), "manage sheet never appeared")

        // The Backup section's action rows are found by accessibility identifier so the
        // test does not depend on the copy.
        let exportRow = app.cells["exportBackupRow"]
        let exportCSVRow = app.cells["exportCSVRow"]
        let importRow = app.cells["importBackupRow"]
        XCTAssertTrue(exportRow.waitForExistence(timeout: 5), "export backup row missing")
        XCTAssertTrue(exportCSVRow.exists, "export CSV row missing")
        XCTAssertTrue(importRow.exists, "import backup row missing")

        let manageTable = app.tables["manageChoresTable"]
        let choreRowPredicate = NSPredicate(format: "identifier == 'manageChoreCell-Manage Test Chore'")

        // Self-heal: a failed earlier run can leave "Manage Test Chore" rows behind (the
        // delete step never ran), so clear any leftovers before adding ours.
        let leftovers = manageTable.cells.matching(choreRowPredicate)
        var guardCount = 0
        while leftovers.firstMatch.exists && guardCount < 12 {
            guardCount += 1
            guard let leftover = hittableMatch(in: manageTable, query: leftovers) else {
                XCTFail("leftover manage rows never became tappable")
                break
            }
            leftover.tap()
            tapButton(onAlert: app, "Delete…")
            tapButton(onAlert: app, "Delete")
        }

        // Add a chore type: the + button, then the name prompt.
        app.navigationBars["Manage Chores"].buttons["Add"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "name prompt never appeared")
        field.tap()
        field.typeText("Manage Test Chore")
        tapButton(onAlert: app, "Add")

        // Scoped to the sheet's table: the home list reloads underneath the sheet (the
        // onChanges callback), so the new chore's name matches in two places otherwise.
        let addedCell = manageTable.staticTexts["Manage Test Chore"]
        XCTAssertTrue(addedCell.waitForExistence(timeout: 5), "new chore type never appeared in the list")

        // Delete it again: tap the row — the cell carries the name-based identifier, since
        // the configuration's text views are double-exposed in the AX tree (and the
        // double-exposure reaches the cell node itself) — then "Delete…", and confirm.
        let rows = manageTable.cells.matching(choreRowPredicate)
        let row = try XCTUnwrap(hittableMatch(in: manageTable, query: rows),
                                "the new manage row never became tappable")
        row.tap()
        tapButton(onAlert: app, "Delete…")
        tapButton(onAlert: app, "Delete")
        XCTAssertFalse(addedCell.waitForExistence(timeout: 5), "chore type survived deletion")

        // One tap on Done closes the sheet; the home screen's own controls become tappable
        // again (existence alone proves nothing while the sheet covers them).
        app.navigationBars["Manage Chores"].buttons["Done"].tap()
        XCTAssertTrue(waitUntilHittable(app.buttons["Manage"]), "manage sheet did not dismiss")
    }

    /// Phase 9 acceptance: the Reminders toggles exist, the permission prompt fires on the
    /// first toggle-on (never at launch), and the toggle persists across a relaunch. Runs
    /// before the reset test alphabetically, so the seeded chores — and Vacuum's per-type
    /// toggle row — are still in the store.
    func testManageRemindersPersist() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        // No prompt without user action: the launch itself shows no alert.
        XCTAssertTrue(app.buttons["Manage"].waitForExistence(timeout: 10), "home screen never appeared")
        XCTAssertEqual(app.alerts.count, 0, "the app asked for notification permission at launch")

        app.buttons["Manage"].tap()
        let manageTable = app.tables["manageChoresTable"]
        XCTAssertTrue(manageTable.waitForExistence(timeout: 5), "manage sheet never appeared")

        // Both toggles exist: the daily digest and a scheduled chore's per-type reminder.
        let digestRow = manageTable.cells["digestToggleRow"]
        XCTAssertTrue(digestRow.waitForExistence(timeout: 5), "digest toggle row missing")
        let digestSwitch = digestRow.switches.firstMatch
        XCTAssertTrue(digestSwitch.waitForExistence(timeout: 5), "digest switch missing")
        XCTAssertEqual(digestSwitch.value as? String, "0", "digest starts off")
        let vacuumRow = manageTable.cells["remindRow-Vacuum"]
        XCTAssertTrue(vacuumRow.waitForExistence(timeout: 5), "Vacuum's per-type reminder row missing")
        XCTAssertTrue(vacuumRow.switches.firstMatch.waitForExistence(timeout: 5),
                      "Vacuum's per-type switch missing")

        // The first toggle-on is what prompts: the system alert appears, and Allow sticks.
        // The permission alert is a system alert — on this iOS it sits in SpringBoard's
        // accessibility tree, not the app's, so it is reached through SpringBoard.
        digestSwitch.tap()
        usleep(1_000_000)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5), "the permission alert never appeared")
        allow.tap()

        // Relaunch: the toggle is still on — the setting outlives the process.
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()
        XCTAssertTrue(app.buttons["Manage"].waitForExistence(timeout: 10), "home screen never reappeared")
        app.buttons["Manage"].tap()
        let reopenedTable = app.tables["manageChoresTable"]
        XCTAssertTrue(reopenedTable.waitForExistence(timeout: 5), "manage sheet never reappeared")
        let reopenedSwitch = reopenedTable.cells["digestToggleRow"].switches.firstMatch
        XCTAssertTrue(reopenedSwitch.waitForExistence(timeout: 5), "digest switch missing after relaunch")
        XCTAssertEqual(reopenedSwitch.value as? String, "1", "the digest toggle did not persist")
    }

    /// Phase 7 acceptance: add → reset → empty. The reset confirmation names both sides'
    /// counts and says up front that it cannot be undone; cancelling keeps everything;
    /// confirming wipes the store, lands on the empty state — and a relaunch does not
    /// re-seed it, because the seed list is for a brand-new store only. Runs before the
    /// last two tests alphabetically, which both tolerate an emptied store (the migration
    /// check uses a temporary one; the summary screen asserts its overview line either way).
    func testResetAllDataShowsEmptyState() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        XCTAssertTrue(app.navigationBars["MyChoreTracker"].waitForExistence(timeout: 15), "home screen never appeared")
        app.buttons["Manage"].tap()
        XCTAssertTrue(app.navigationBars["Manage Chores"].waitForExistence(timeout: 5), "manage sheet never appeared")

        // Add a chore type so the reset has something of its own to delete.
        app.navigationBars["Manage Chores"].buttons["Add"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "name prompt never appeared")
        field.tap()
        field.typeText("Reset Test Chore")
        tapButton(onAlert: app, "Add")

        // The reset row sits below the fold in the sheet — scroll until it is hittable.
        let manageTable = app.tables["manageChoresTable"]
        let resetQuery = app.cells.matching(NSPredicate(format: "identifier == 'resetAllDataRow'"))
        let resetRow = try XCTUnwrap(hittableMatch(in: manageTable, query: resetQuery),
                                     "reset row never became tappable")
        resetRow.tap()

        // The confirmation names both sides' counts and says up front it cannot be undone.
        // (The predicate avoids the apostrophe in "can't" — it would end the quoted literal.)
        let warning = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS 'be undone'"))
            .firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5), "reset confirmation never appeared")
        XCTAssertTrue(warning.label.contains("Deletes"),
                      "confirmation does not name what it deletes: \(warning.label)")

        // Cancelling keeps everything: the sheet stays open and the added chore survives.
        tapButton(onAlert: app, "Cancel")
        XCTAssertTrue(app.navigationBars["Manage Chores"].exists, "cancelling the reset closed the sheet")
        // Give the alert's dismissal a beat so the next tap lands on the row, not the alert.
        usleep(600_000)
        XCTAssertTrue(manageTable.staticTexts["Reset Test Chore"].exists,
                      "cancelling the reset deleted data")

        // Confirming for real: the sheet closes and the home list shows the empty state.
        resetRow.tap()
        tapButton(onAlert: app, "Reset")
        XCTAssertTrue(app.staticTexts["No chores yet"].waitForExistence(timeout: 10),
                      "home list did not land on the empty state after reset")
        XCTAssertTrue(app.buttons["Add Chores"].exists, "empty-state action missing after reset")

        // A relaunch must not re-seed: the seed list is for a brand-new store only.
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()
        XCTAssertTrue(app.navigationBars["MyChoreTracker"].waitForExistence(timeout: 15),
                      "home screen never appeared after relaunch")
        XCTAssertTrue(app.staticTexts["No chores yet"].waitForExistence(timeout: 10),
                      "relaunch re-seeded the store after a reset")
    }

    /// Phase 8 acceptance: search narrows the list live to exactly one seeded chore, a query
    /// nothing matches shows the no-match state with a clear action, and clearing restores the
    /// full list. Runs before the reset test alphabetically (F < R), so the store still holds the
    /// seeded chores it searches for.
    func testFindChoresBySearch() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        XCTAssertTrue(app.navigationBars["MyChoreTracker"].waitForExistence(timeout: 15), "home screen never appeared")

        let search = app.searchFields["choreSearchField"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "search field never appeared")

        // The seeded store holds "Vacuum"; searching for it narrows the list to exactly one row.
        search.tap()
        search.typeText("Vacuum")
        var singleRow = false
        for _ in 0..<20 {
            if app.tables.cells.count == 1 { singleRow = true; break }
            usleep(250_000)
        }
        XCTAssertTrue(singleRow, "search did not narrow the list to one row; cells: \(app.tables.cells.count)")
        XCTAssertTrue(app.tables.cells.firstMatch.staticTexts["Vacuum"].exists,
                      "the one remaining row is not Vacuum")

        // A query nothing matches shows the no-match state with a clear action.
        search.typeText("zzz")
        let noMatch = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS 'No chores match'"))
            .firstMatch
        XCTAssertTrue(noMatch.waitForExistence(timeout: 5), "no-match state never appeared")
        XCTAssertTrue(app.buttons["Clear Search"].exists, "clear-search action missing")

        // Clearing restores the full list.
        app.buttons["Clear Search"].tap()
        XCTAssertTrue(app.staticTexts["Vacuum"].waitForExistence(timeout: 5),
                      "clearing the search did not restore the list")
        XCTAssertGreaterThan(app.tables.cells.count, 1,
                             "clearing the search did not restore the full list")
    }

    /// The empty-store guard: recording a chore event needs a chore type to log against, so with
    /// no chore types the home "+" guides to Manage Chores instead of opening a dead-end editor.
    /// Resets the store first, so it runs after the tests that need the seeded list (alphabetically
    /// after QuickAction) and leaves the store empty for the tests that follow — Reset, the
    /// migration check, and the summary screen all tolerate an emptied store.
    func testRecordingNeedsAChoreTypeFirst() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        XCTAssertTrue(app.navigationBars["MyChoreTracker"].waitForExistence(timeout: 15), "home screen never appeared")

        // With the seeded store, the home "+" opens the editor as before (the guard stays out).
        app.buttons["addEventButton"].tap()
        XCTAssertTrue(app.navigationBars["Add/Edit Chore"].waitForExistence(timeout: 5),
                      "home + did not open the editor with chore types present")
        app.navigationBars["Add/Edit Chore"].buttons["Done"].tap()
        XCTAssertTrue(waitUntilHittable(app.buttons["addEventButton"]), "editor did not dismiss")

        // Empty the store so the guard has nothing to log against.
        app.buttons["Manage"].tap()
        XCTAssertTrue(app.navigationBars["Manage Chores"].waitForExistence(timeout: 5), "manage sheet never appeared")
        let manageTable = app.tables["manageChoresTable"]
        let resetQuery = app.cells.matching(NSPredicate(format: "identifier == 'resetAllDataRow'"))
        let resetRow = try XCTUnwrap(hittableMatch(in: manageTable, query: resetQuery),
                                     "reset row never became tappable")
        resetRow.tap()
        tapButton(onAlert: app, "Reset")
        XCTAssertTrue(app.staticTexts["No chores yet"].waitForExistence(timeout: 10),
                      "home did not land on the empty state after reset")

        // Now the home "+" guides to Manage Chores instead of the dead-end editor.
        app.buttons["addEventButton"].tap()
        let guidance = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS 'needs a chore type'"))
            .firstMatch
        XCTAssertTrue(guidance.waitForExistence(timeout: 5), "empty-store guard never showed guidance")
        XCTAssertFalse(app.navigationBars["Add/Edit Chore"].exists,
                       "the dead-end editor opened despite there being no chore types")

        // The guidance offers the way forward: Manage Chores, where chore types are added.
        tapButton(onAlert: app, "Manage Chores")
        XCTAssertTrue(app.navigationBars["Manage Chores"].waitForExistence(timeout: 5),
                      "the guidance did not open Manage Chores")
    }

    /// One-tap Done: the editor sheet's explicit Done bar button dismisses it in a single tap
    /// (a sheet has no back button to fall back on).
    func testEditorDoneDismissesSheet() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        XCTAssertTrue(app.navigationBars["MyChoreTracker"].waitForExistence(timeout: 15), "home screen never appeared")
        app.tables.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["Oldest"].waitForExistence(timeout: 5), "selected chore list never appeared")

        app.navigationBars.buttons["Add"].tap()
        XCTAssertTrue(app.navigationBars["Add/Edit Chore"].waitForExistence(timeout: 5), "editor sheet never appeared")

        app.navigationBars["Add/Edit Chore"].buttons["Done"].tap()
        XCTAssertTrue(waitUntilHittable(app.buttons["Oldest"]), "one tap on Done did not dismiss the editor")
    }

    /// Regression for the keyboard-clipping report: typing in the notes box used to scroll the
    /// form so far that the box's top — and the line being typed — slipped under the sheet's bar.
    /// The editor now scrolls the caret line into view instead of the Save button; assert the
    /// box stays between the bar and the keyboard while the keyboard is up.
    func testEditorKeepsTypingLineVisible() throws {
        let app = XCUIApplication(bundleIdentifier: appBundleID())
        app.terminate()
        for _ in 0..<10 where app.state != .notRunning { usleep(500_000) }
        app.launch()

        // Same path as the one-tap Done test: home row -> detail -> Add -> editor.
        app.tables.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["Oldest"].waitForExistence(timeout: 5), "selected chore list never appeared")
        app.navigationBars.buttons["Add"].tap()
        XCTAssertTrue(app.navigationBars["Add/Edit Chore"].waitForExistence(timeout: 5), "editor sheet never appeared")

        let notes = app.textViews.firstMatch
        XCTAssertTrue(notes.waitForExistence(timeout: 5), "notes box never appeared")
        notes.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "keyboard never appeared")
        notes.typeText("Regression check")
        // Give the keyboard lift and the caret re-scroll their final layout passes.
        usleep(1_200_000)

        let bar = app.navigationBars["Add/Edit Chore"]
        XCTAssertGreaterThanOrEqual(notes.frame.minY, bar.frame.maxY - 1,
                                    "the notes box slipped under the sheet's bar while typing")
        XCTAssertLessThanOrEqual(notes.frame.maxY, keyboard.frame.minY + 1,
                                 "the notes box runs under the keyboard while typing")
    }

    /// Polls until `element` is frontmost and tappable. A button that merely exists in the
    /// tree says nothing about whether the sheet covering it has gone away — controls behind
    /// a page sheet stay in the hierarchy the whole time.
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.isHittable { return true }
            usleep(250_000)
        }
        return element.isHittable
    }

    /// Scrolls `table` until `query` has a hittable match. A freshly added row lands below
    /// the fold in the sheet, and leftovers from failed runs sit further down still.
    private func hittableMatch(in table: XCUIElement, query: XCUIElementQuery, attempts: Int = 10) -> XCUIElement? {
        for _ in 0..<attempts {
            if let hit = query.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                return hit
            }
            table.swipeUp()
            usleep(400_000)
        }
        return nil
    }

    /// Taps a button on the frontmost alert or action sheet. UIAlertController(.alert) usually
    /// shows up under `alerts`, but which query reaches it has varied across iOS versions, so
    /// fall back to the app's button tree (action-sheet buttons live there directly).
    private func tapButton(onAlert app: XCUIApplication, _ title: String) {
        let scoped = app.alerts.buttons[title]
        if scoped.waitForExistence(timeout: 3) {
            scoped.tap()
            return
        }
        let direct = app.buttons[title]
        XCTAssertTrue(direct.waitForExistence(timeout: 5), "alert button '\(title)' never appeared")
        direct.tap()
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