# ChoreTracker — UI refresh & enhancement plan

Branch: `modernize-for-ios27`. Constraints: **local-only storage stays** (Core Data on device,
no CloudKit, no server). Deployment target is currently iOS 15.0; the app is storyboard +
`UITableView` + `NSFetchedResultsController`.

---

## 1. Why the current screen is unusable

Verified by running the built app on iPhone 18 Pro (iOS 27 simulator) and toggling appearance
with `xcrun simctl ui booted appearance dark|light`:

| Appearance | Result |
| --- | --- |
| Light | Rows readable: `Bathroom · a moment ago`, `Dishwasher · No Entries`, etc. |
| Dark | Matches the phone screenshot: black table background, white card shells, black note boxes, chore names and "No Entries" invisible |

Root causes, in order of impact:

1. **Dark mode is not handled.** `ChoreTracker/Info.plist` has no `UIUserInterfaceStyle`, so iOS
   hands the app a dark interface. The storyboard pins hardcoded light colors
   (`ChoreTracker/Base.lproj/Main.storyboard:60,101,188,229,314,327,339,344,354`) and leaves the
   cell labels at `nil` textColor (`:78,97,206,226`), which resolves to the *adapting* label
   colour — white in dark mode, on a hardcoded white card → invisible text. The `UITextView`
   areas and the table background resolve to black.
2. **The cell constraints are broken.** `misplaced="YES"` on the cell container, both labels and
   the notes text view (`Main.storyboard:69,72,81,91` for the home cell; `:197,200,209,219` for
   the selected-chore cell). The text view carries `width = 311` and `height = 83` *and* is pinned
   leading/trailing/bottom at 8pt, so Auto Layout satisfies the cell by **breaking** constraints.
   The rendered cell depends on which constraint UIKit drops — different widths can render
   differently, and it is what leaves the black boxes floating inside the white shells.
3. **Fixed 150pt rows** (`MainVC.swift:122`, `SelectedChoreVC.swift:114`, `SummaryVC.swift:94`)
   with a 102pt empty bordered notes box. Five rows per screen, most of it blank.
4. **`black` nav bar style** (`Main.storyboard:18`) plus white tint overrides (`:143,381`) are the
   deprecated iOS 12-era idiom; on iOS 26 the bar is scroll-edge/glass and the overrides make the
   chrome inconsistent.

### Correctness issues found while reading (fix alongside the UI)

| Issue | Where | Effect |
| --- | --- | --- |
| A "recent event" is *created* for every type with no events, inside the shared `context`, never saved | `MainVC.swift:267-274`, `ChoreDetailsVC.swift:134-141` | Pollutes the managed object context; the next `saveContext()` persists empty events with `date == nil` |
| Force unwraps on possibly-nil Core Data values | `SelectedChoreVC.swift:123`, `ChoreDetailsVC.swift:44,158,180,246` | Crash on empty store / editing an event with no date |
| `Date.getElapsedInterval()` future-date test is tautological (`self.timeIntervalSinceNow > Date().timeIntervalSinceNow + 1000`) | `Date+getElapsedInterval.swift:22` | Dead branch; no hours/minutes granularity, string never refreshes while visible |
| `UIView.bindToKeyboard()` mutates `frame.origin.y` on a constraint-managed view | `UIViewExt.swift:16-38` | Fights Auto Layout; its own comment says it breaks the simulator keyboard |
| `didSelectRowAt` uses `objs[indexPath.row]`, ignoring the section | `MainVC.swift:63` | Wrong object once sections exist |
| `SummaryVC.swift`, `ChoreTypeCell.swift` are not in the app target's Sources phase | `project.pbxproj` | Dead code that still looks live |
| `ChoreType+CoreDataProperties.swift` lives outside the project folder (`path = "../…"`) | repo root | Fragile file reference; move into `ChoreTracker/` |
| Quick action type is `com.SJS.ChoreTracker.addChoreEvent` while the bundle id is now `com.SJS.ChoreTrackerTest` | `Info.plist:43`, `SceneDelegate.swift:87` | Works today only because both strings match each other; re-check when identifiers change |
| "Most Recent" is a denormalized attribute updated only from the editor | `ChoreDetailsVC.swift:149-194` | Goes stale if an event is created/deleted elsewhere |

---

## 2. Enhancement ideas (all local-only)

**Log a chore where you see it.** One-tap **Done** on the home row (swipe action or a trailing
button) writes a `ChoreEvent` with `date = now`; long-press opens the editor with notes. Right now
a single "done" costs four taps and three screens.

**Due dates, which the app doesn't have.** Add `intervalDays` (and optional `dueDate`) to
`ChoreType`. Compute `dueIn = lastDone + intervalDays` in a pure function, then section the home
list: **Overdue · Due today · Upcoming · Never logged**. This turns the app from a diary into a
tracker.

**Chore type management.** `createChoreTypes()` (`MainVC.swift:281-313`) hardcodes nine types and
there is no way to add, rename, delete, archive, or reorder one. A "Manage chores" screen (or
edit mode on the home list) fixes that and lets the seed list be user-owned instead of
hardcoded.

**Per-type history that reads like history.** Group events by month with a count header, show the
absolute date, and show "last done" + "done N times". Today it's a 150pt stack of identical empty
boxes.

**A real summary screen.** `SummaryVC.swift` exists and is dead. Give it weekly/monthly completion
counts, per-chore share, and longest streak. Swift Charts needs iOS 16+, so this phase needs a
deployment-target bump decision.

**Safety for local-only data.** JSON/CSV export and import through the Files app + share sheet, a
"Reset all data" with confirmation, and delete-with-undo. Local-only means no iCloud recovery, so
export is the backup story.

**Local notifications** (optional): one daily "3 chores are overdue" notice, per-type reminders
opt-in. Still on-device.

**Search / filter on the home list**, plus an empty state with a call to action (the app currently
seeds data on first launch, so a genuine empty state only appears after deletion).

**Housekeeping**: delete dead files, move the stray CoreData file into the target folder, replace
League Gothic/Junction with the system font (or keep it only for the nav title), adopt Dynamic
Type everywhere, add VoiceOver labels, and add unit tests for the pure date/due logic.

---

## 3. Phased plan

Each phase leaves the app buildable, runnable, and green under `./Scripts/run-logic-tests.sh`
and `./Scripts/run-ui-tests.sh`, and records what changed in a new `##` section when done.
Nothing is committed unless you ask.

### Phase 0 — Make the screen legible (no redesign) — **implemented, see §5**
Smallest change that fixes "unusable".

- Add `UIUserInterfaceStyle` handling: replace every hardcoded storyboard color with semantic
  colors (`systemBackground`, `secondarySystemBackground`, `label`, `secondaryLabel`) and drop the
  white `tintColor` overrides; let the nav bar use the default `standard` style.
- Delete the notes `UITextView` from the cell; render the name + relative date + a single-line
  note preview with `UIListContentConfiguration`.
- Remove the conflicting `width`/`height` constraints, clear `misplaced="YES"`, and switch to
  `UITableView.automaticDimension` row height.
- Make `getRecentChoreEvent` return `ChoreEvent?` instead of fabricating objects.
- **Accept:** dashboard and selected-chore list readable in light **and** dark; no Auto Layout
  conflict lines in console; existing UI tests pass.

### Phase 1 — Foundation: design tokens + safe data layer
- `Assets.xcassets` color sets (light/dark) + a small `Theme` (spacing, corner radius, fonts) and
  a `Typography` that uses Dynamic Type: `preferredFont(forTextStyle:)` plus
  `adjustsFontForContentSizeCategory = true` on every label.
- Extract a `ChoreStore` around the Core Data stack (fetch/save/delete, migration-aware container)
  so screens stop reaching for the global `context` (`AppDelegate.swift:69-70`).
- Remove the force unwraps; add `guard` paths + error surfacing.
- Replace `bindToKeyboard()` with `UIKeyboardLayoutGuide` (iOS 15+).
- Decide here: bump `IPHONEOS_DEPLOYMENT_TARGET` from 15.0 (recommend 17.0 to unlock Swift Charts
  and current APIs).
- **Accept:** a debug-only appearance/toggle screen (or launch arg) that renders the app in light,
  dark, and max Dynamic Type for verification.
- **Done:** see §6. Due-date fields (decision 5) were deferred to Phase 4.

### Phase 2 — Home screen redesign — **done, commit `1fb90a3`**
- Row = chore name, relative "last done", optional note preview, status chip (`Overdue 3d` /
  `Due today` / `Done 2d ago`).
- Sections Overdue / Due today / Upcoming / Never logged; sort control becomes a `UIMenu` with
  Most recent · Name · Due date · Least often.
- One-tap **Done** (swipe action + trailing button), long-press → editor with notes.
- Pull-up "Manage chores" sheet: add, rename, delete, archive, reorder types; drop the hardcoded
  seed list except for first-launch defaults.
- Empty state.
- **Accept:** logging a chore takes one tap; every row reads as data, not chrome; VoiceOver reads
  "Vacuum, overdue by 3 days, double tap to mark done".

### Phase 3 — Detail screens — **implemented, see §7**
- Chore detail = header (last done, count, interval) + events grouped by month, each row tappable.
- Event editor as a **sheet** (not a pushed full screen): `UISheetPresentationController`,
  keyboard-safe, notes-first, with the picker limited to the current type when adding from a detail.
- Delete → confirmation + `UIAction` undo instead of the bare trash button (`Main.storyboard:380`).
- Fix `mostRecent` staleness by deriving it from the events relationship rather than maintaining
  it in the editor.
- **Accept:** edit an event with a nil date without crashing; undo restores it.

### Phase 4 — Summary & insight
- Revive `SummaryVC`: week/month toggles, per-chore counts, streaks, Swift Charts bar chart.
- Add `ChoreType.intervalDays`, `archivedAt`, and a lightweight migration (`NSPersistentContainer`
  automatic lightweight migration; mapping model only if you need data repair).
- Optional: local notifications for overdue chores.
- **Accept:** model migration verified against an existing store (seed data → upgrade → data
  intact), asserted in a UI test.

### Phase 5 — Data safety, accessibility, cleanup
- Export/import JSON via Files + share sheet; schema-versioned and lossless for both entities.
- Accessibility audit: Dynamic Type at AX sizes, contrast ratios in both appearances, focus
  order, `accessibilityLabel` on custom controls.
- Remove dead files (`SummaryVC` gets replaced or deleted, `ChoreTypeCell`), move
  `ChoreType+CoreDataProperties.swift` into `ChoreTracker/`, trim the unused font files from
  `UIAppFonts`.
- Unit tests for due-date/relative-date logic; extend the UI tests with dark-mode launch,
  one-tap Done, manage-chores, export round-trip.
- **Accept:** `xcodebuild build` + `./Scripts/run-ui-tests.sh` green on simulator; export → wipe →
  import restores the same counts.

### Phase 6 — Edge polish: accessibility-size wrapping + identifier audit — **implemented, see §12**
The loose ends §9 recorded plus the §1 watch item. Small; no new surface area.

- Wrap rather than ellipsize single-line text at AX sizes: the home row's meta line (chip +
  "last done") and the Manage sheet's row titles ("Export Backup…", long chore names with
  frequencies). Follow `ChoreCell`'s existing `isAccessibilityCategory` layout toggle instead of
  inventing a second mechanism.
- Quick-action identifier audit: the `Info.plist` shortcut type `com.SJS.ChoreTracker.addChoreEvent`
  works only because `SceneDelegate` compares it to the same literal. Make the coupling explicit —
  one shared constant, or a debug assertion — so a bundle-id change can't silently break the
  Home Screen quick actions. `testQuickActionOpensAddScreen` stays the guard.
- **Accept:** no ellipsized meta or row-title text at ax-xxxl in either appearance (verified with
  the marker-watcher screenshot harness); the quick-action test stays green; the constraint log
  is still 0.

### Phase 7 — Data-safety completion: CSV companion + reset all data — **implemented, see §14**
Finishes §2's "safety for local-only data" list. The Phase 5 JSON backup remains the only
import path.

- CSV export beside the JSON one: `ChoreTracker-Types-<date>.csv` (name, interval days, archived
  flag) and `ChoreTracker-Events-<date>.csv` (ISO 8601 date, type name, notes), shared together
  from the same Manage-sheet section. CSV is the human-readable companion — deliberately *not*
  lossless and *not* importable; the JSON file stays the restore path.
- "Reset all data…" in the Manage sheet: a destructive confirmation that names both sides' counts
  ("Deletes 12 events and 8 chore types"), wipes through `ChoreStore`, and lands on the Phase 2
  empty state — no re-seed, the seed list is first-launch only.
- **Accept:** reset requires the confirmation and says up front it cannot be undone; after reset
  the home list shows the empty state; a UI test covers add → reset → empty; the CSV header
  matches the documented columns; both test scripts green.

### Phase 8 — Findability: search and filter on the home list — **implemented, see §15**
§2's last unbuilt idea. The empty state exists; a long list still has no way to narrow it.

- A search field (nav-bar search controller vs. pull-down text field — decide against the current
  bar-button layout) filtering by chore name and note-preview text, live, via an `NSPredicate` on
  the existing `NSFetchedResultsController` fetch.
- Filtering composes with sections and sort: a section whose rows are all filtered out collapses;
  clearing the search restores the full list and the section state.
- No-match state: "No chores match …" with a clear-search action, distinct from the
  never-seeded empty state.
- **Accept:** typing narrows the list without a reload flash; section/sort behavior is unchanged
  with an empty query; a UI test searches one seeded name and asserts exactly one row; VoiceOver
  announces the filtered count.

### Phase 9 — Local notifications (the §2 option, scheduled here) — **implemented, see §18**
Still on-device: no servers, no CloudKit. `UNUserNotificationCenter` only.

- Opt-in first: a Reminders section in the Manage sheet with a daily-digest toggle and per-type
  toggles. The permission prompt fires on the first toggle-on, never at launch.
- Daily overdue digest ("3 chores are overdue"): rescheduled from `ChoreStore`'s save path with
  the current counts and a user-pickable hour (sane default), cancelled when nothing is overdue.
- Per-type due reminders: when a type's computed `dueIn` (lastDone + intervalDays) lands today, a
  one-shot reminder at that type's chosen hour, rescheduled on Done / archive / edit.
- The scheduling decisions (which notifications, when, content strings) live in pure functions
  covered by `ChoreTrackerLogicTests`; a debug screen lists pending notifications for simulator
  verification; UI tests assert the toggles exist and persist.
- **Accept:** no prompt without user action; the digest count matches the Overdue section after a
  Done; the scheduling logic is unit-tested; both scripts green.

### Phase 10 — SwiftUI migration (decision 1's "Phase 6 option", renumbered here)
The big one, last: home list and editors rebuilt in SwiftUI on top of `ChoreStore`, the reusable
part decision 1 was waiting for.

- One screen at a time, each step committed green: the home list (`MainVC` + `ChoreCell` +
  sections) first, then the event editor sheet (`ChoreDetailsVC`). UIKit keeps the app shell, nav
  chrome and the Manage sheet; SwiftUI screens are hosted in `UIHostingController` (SwiftUI
  content cannot join a `UIStackView`).
- `ChoreStore` becomes the observable data layer (`@Observable`, available on the iOS 17 target);
  screens stop reaching for `NSFetchedResultsController` directly except where the UIKit list
  remains.
- Preserve every accessibility identifier and VoiceOver phrase the UI tests and §2's acceptance
  text depend on ("Vacuum, overdue by 3 days, double tap to mark done"); update tests only for
  structural change, never to weaken an assertion.
- **Accept:** behavior parity with the pre-migration app (one-tap Done, sections, sort, manage and
  backup unchanged); `run-ui-tests.sh` green in both appearances; dark/AX screenshots re-verified
  through the capture harness; logic tests untouched and green.

---

## 4. Decisions needed before Phase 1

Locked on 2026-12-07, before any Phase 1 code: see §6.

1. **Framework direction.** Recommend staying on UIKit and refreshing incrementally (Phases 0-3);
   a SwiftUI rewrite of the list + editors is a Phase 6 option once `ChoreStore` exists, since the
   data layer is the reusable part.
2. **Appearance**: support dark mode properly (recommended) vs force light via
   `UIUserInterfaceStyle = Light` (fastest fix, ships the phone screenshot problem away).
3. **Keep League Gothic / Junction?** Recommend system font for body, custom face only for the
   nav title, if at all — the condensed 20pt face is the reason text reads tiny.
4. **Deployment target**: bump to 17.0 (unlocks Swift Charts, `UIListContentConfiguration`
   refinements, better keyboard APIs) or stay at 15.0.
5. **Due dates**: add `intervalDays` to the model now (recommended) or ship the visual refresh
   first and add the model change in Phase 4.

---

## 5. Phase 0 — what changed (2026-12-06)

| File | Change |
| --- | --- |
| `Base.lproj/Main.storyboard` | Every hardcoded color deleted. The three view backgrounds and the launch screen now use `systemColor="systemBackgroundColor"` (added the `Color styles` capability). Both cell prototypes are now empty shells (`customClass` + `reuseIdentifier` only): the notes `UITextView`, the fixed `width`/`height` constraints and all `misplaced="YES"` flags are gone, and the `barStyle="black"` plus the two white `tintColor` overrides were removed. |
| `ChoreCell.swift`, `SelectedChoreCell.swift` | Rows are built in code: name (`.headline`, `.label`) with the relative time on the same baseline (`.subheadline`, `.secondaryLabel`), plus an optional one-line note that collapses the row when empty. `adjustsFontForContentSizeCategory = true`. No IBOutlets, so nothing can bind to a deleted view. |
| `MainVC.swift`, `SelectedChoreVC.swift` | `rowHeight = UITableView.automaticDimension` with `estimatedRowHeight = 64`, replacing the fixed 150pt. `getRecentChoreEvent` returns `ChoreEvent?` and no longer inserts throwaway events into the shared context. |
| `ChoreDetailsVC.swift` | Same nil-returning fix; notes box styling moved to `applyNotesStyling()` (`.secondarySystemBackground` + `UIColor.separator`), re-resolved in `traitCollectionDidChange` because `CALayer.borderColor` is a static `CGColor` snapshot. |
| `ChoreTypeCell.swift` | Dead file (not in the Sources phase), but its `UIColor.black.cgColor` was the last hardcoded color in source; now semantic + trait-refreshed. Dead commented-out code and the unused `DateFormatter` removed. Delete outright in Phase 5. |
| `AppDelegate.swift` | `applyNavigationBarStyle()` sets `UINavigationBarAppearance().configureWithDefaultBackground()` on `standard`/`compact`/`scrollEdge`, so the bar and status bar adapt. The League Gothic nav title is kept at a `UIFontMetrics`-scaled size with `.label` foreground (decision 3: custom face for the title only). |
| `Base.lproj/LaunchScreen.storyboard` | White background → `systemBackgroundColor`. |

**Deviation from the checklist:** rows use hand-built labels rather than
`UIListContentConfiguration`. The configuration stacks secondary text *below* the primary text,
which loses the current "name left / elapsed right on one line" layout; the labels reproduce it and
still get semantic colors and Dynamic Type. Swap to a configuration in Phase 2 when the row is
redesigned anyway.

**Verification**
- `xcodebuild build` → `** BUILD SUCCEEDED **`, no new warnings (the pre-existing
  "Plain Style unsupported in a Navigation Item" comes from the old `backBarButtonItem style="plain"`).
- `./Scripts/run-ui-tests.sh` → 2/2 passing, run twice: once in light and once with
  `simctl ui … appearance dark`.
- Simulator log after launch: 0 "Unable to simultaneously satisfy" lines (was reporting broken
  cell constraints before).
- Pixel-sampled screenshots on iPhone 18 Pro: light → page/nav bar `#FFFFFF`/`#F4F4F4` with black
  text; dark → page `#000000` with white text and `.secondaryLabel` grays. Title, both segment
  labels, all nine rows and the note line are legible in both appearances.

Not touched by Phase 0 (deferred by the plan): the keyboard `frame` hack, the remaining force
unwraps, `mostRecent` denormalization, `SummaryVC`, the section-blind `didSelectRowAt`. Phase 1
removed the keyboard hack and the force unwraps; the rest is still open.

---

## 6. Phase 1 — what changed (2026-12-07)

**Decisions.** 1 UIKit, refreshed incrementally (SwiftUI list + editors stay a Phase 6 option).
2 Dark mode supported properly. 3 System font for body, League Gothic only on the nav title.
4 Deployment target 15.0 → 17.0. 5 Due-date fields deferred to Phase 4, so this phase is tokens +
data-layer safety only.

| File | Change |
| --- | --- |
| `Assets.xcassets` | New colour sets `Accent`, `Overdue`, `DueToday`, `Done`, each with an explicit light and dark value. |
| `Theme.swift` (new) | `Theme` (spacing, corner radii, accent + status tints resolved from the asset catalog with system fallbacks) and `Typography` (Dynamic Type text styles, the `UIFontMetrics`-scaled nav title, and a `label(_:color:alignment:)` helper that sets `adjustsFontForContentSizeCategory`). |
| `ChoreStore.swift` (new) | Owns the `NSPersistentContainer`: store URL moved from the Library root into Application Support, load with automatic lightweight migration, `fetch(_:) throws`, `save() throws` (merge-on-conflict + rollback), `delete(_:)`, `newObject(_:)`, `transientContext()` for editors, and `isAvailable` / `loadError` so a broken store is reported instead of crashing. `AppDelegate` keeps `sharedModel` / `saveContext` as shims. An existing install's old store is left in place rather than moved. |
| `ChoreTracker.xcdatamodeld` | `ChoreTracker2` added as the current model (same entities, no new fields yet) so the migration path is exercised before Phase 4 adds columns. |
| Force unwraps | `ChoreType.name!` → `?? "Untitled chore"`, global `context` → `ChoreStore.shared`, `mostRecent!` → `?? []`, `date!` → `if let`, `persistentStores.first!.url` → `ChoreStore.storeURL`, `AppDelegate.awakeFromNib` logs the load failure instead of `fatalError`. |
| `UIViewExt.swift` (deleted) | `bindToKeyboard()` (keyboard `frame` math) is gone; `ChoreDetailsVC` and `MainVC` pin their bottom anchors to `UIKeyboardLayoutGuide.keyboardAnchorGuide`. |
| `ChoreCell.swift`, `SelectedChoreCell.swift` | Name keeps `.defaultHigh` horizontal compression resistance and the trailing time `.defaultLow`, so the time truncates before the chore name does; from `isAccessibilityCategory` the row stacks (name over time) and re-layouts through `registerForTraitChanges([UITraitPreferredContentSizeCategory.self])`. |
| `Main.storyboard` | `adjustsFontForContentSizeCategory="YES"` plus a Dynamic Type `style` on the labels that still live in IB, and `accessibilityIdentifier` (`choreCell`, `selectedChoreCell`, `choreTitle`) because a prototype cell's built-in identifier is not queryable by XCUITest. |
| `SceneDelegate.swift`, `HomeViewController.swift` | `DebugLaunchOptions` (`--debug-verification`, `--debug-appearance=light\|dark`, `--debug-content-size=large\|ax-large\|ax-xxxl`) applied to the window **after** `makeKeyAndVisible()` — setting `traitOverrides` before that silently drops the override — plus a debug bar button and a modal segue into the verification screen. |
| `DebugVerificationVC.swift` (new, whole file inside `#if DEBUG`) | Appearance / Dynamic Type segmented controls, the four chip tints, a home-row preview that reflows at accessibility sizes, and the Core Data load status. "Open App" swaps in the real root controller so the overrides apply to the actual screens. |

**Verification**
- `xcodebuild build` Debug → `** BUILD SUCCEEDED **`; `-configuration Release` on
  `generic/platform=iOS Simulator` → `** BUILD SUCCEEDED **`, which is what proves the debug screen
  stays out of Release. Only the pre-existing warnings (storyboard "Plain Style unsupported",
  AppIntents metadata) remain.
- `./Scripts/run-ui-tests.sh` → 2/2 passing (`testLaunchAndAddChoreEvent`, `testQuickActionOpensAddScreen`).
- iPhone 18 Pro screenshots: home light and dark at default type; home light and dark at
  `.accessibilityExtraExtraExtraLarge` with stacked rows — names fully readable, sort control fits,
  nothing clipped; verification screen light and dark at the same size.
- `simctl spawn … log show --predicate 'eventMessage CONTAINS "Unable to simultaneously satisfy"'`
  → no matches, so no broken constraint sets.

**Still open after Phase 1:** `intervalDays` / `dueDate` / `archivedAt` (Phase 4), home sections and
the `UIMenu` sort (Phase 2), sheet-based event editor (Phase 3), `SummaryVC` + Swift Charts
(Phase 4), export/import and dead-file cleanup (Phase 5).

## 7. Phase 3 — what changed (2026-12-11)

**Decisions.** Undo is a value snapshot (`ChoreStore.EventSnapshot` — chore type, date, notes) rather
than a reference to the deleted object: after `viewContext.delete` the row is re-created from the
snapshot, and a `ChoreEvent` with no chore type deletes but cannot be restored
(`deleteWithSnapshot` returns `nil`, so no undo is offered — no force unwrap). The detail screen
replaces `NSFetchedResultsController` with a plain fetch + month grouping: one chore's history is
small and the month sections are derived state. The editor opens at the sheet's **large** detent —
at the medium detent the date picker and Save sit below the fold.

| File | Change |
| --- | --- |
| `ChoreStore.swift` | Event write API: `save(event:existing:type:chosenType:date:notes:)` re-derives `mostRecent` for the chosen type **and** the event's previous type; `deleteWithSnapshot(_:) -> EventSnapshot?`; `restore(snapshot:)` re-creates and re-derives. `clearMostRecentIfNeeded(for:)` removed — the store is the sole owner of `mostRecent`; the editor no longer maintains it. |
| `ChoreDetailsVC.swift` | Editor presented as a `.pageSheet` from storyboard id `aeChore` (detents `.medium`/`.large`, grabber, Done on the left because a sheet has no back button, trash "Delete entry" on the right hidden when adding). Notes-first form; picker scoped to one chore when adding from a detail. Delete confirms, then hands the snapshot to the presenter via `onEventDeleted`. Keyboard-safe: the sheet's `keyboardLayoutGuide` does not track the keyboard, so the scroll view's bottom is a constraint driven from the keyboard notification frames (animated with the keyboard); Save is scrolled into view on focus, on keyboard-up and on every layout pass; the fill constraint subtracts the stack's padding so Save never rests below the fold. |
| `SelectedChoreVC.swift` | Detail screen: summary header (last done, entry count, schedule), events grouped by month ("December 2026 · 10 entries"; undated legacy events in a "No Date" section), rows open the editor scoped to that event, delete offers an undo banner that restores the entry. Most Recent / Oldest segment kept. |
| `UndoBanner.swift` (new) | Transient bottom banner — message + Undo action, auto-hides after 6 s, replaces any existing banner. Shown via `UIViewController.showUndoBanner(message:onUndo:)`. Registered in `project.pbxproj` (classic project, no synchronized groups). |
| `MainVC.swift` | "+" built in code and presents the editor sheet; long-press opens the editor scoped to that chore (was a full-screen segue); `onDismiss` resets the selection suppression the long-press sets; `reloadSections()` internal so the quick-action sheet shares one refresh path. |
| `SceneDelegate.swift` | "Add Completed Chore" quick action presents the editor sheet; `QuickAction.addChoreEventSegue` removed. |
| `Main.storyboard` | Every `show` segue to the editor scene and both storyboard "+" bar buttons removed (the editor is sheet-presented from code); editor stack reordered notes-first; `<inferredMetricsTieBreakers>` block (it only referenced a deleted segue) removed. Outlets and scene identifiers untouched. |

**Verification**
- Debug and Release builds succeed (Release proves the `#if DEBUG` harness stays excluded).
- `./Scripts/run-ui-tests.sh` → 2/2 passing; the committed suite is unchanged.
- Light **and** dark captured through a throwaway UI-test copy of the repo (scratch only; the
  committed test file stays untouched): home, detail, editor at rest, editor with keyboard up,
  delete confirmation, undo banner — all legible in both appearances; "Save Chore" fully visible at
  rest and above the keyboard in both.
- Delete → confirm → undo restores the entry in both appearances (row back, header count updates).
- `simctl spawn … log show` for "Unable to simultaneously satisfy" / "Probably at fault" → no
  matches. Keyboard geometry confirmed with an instrumented scratch run: the lift animates the
  scroll view's bottom to the keyboard top and the scroll settles with Save fully visible and a
  16 pt margin.
- Remaining build warnings are all pre-existing (storyboard "Plain Style unsupported", AppIntents
  metadata, unused `left`/`right` in the Phase 2 sort comparator — present at `1fb90a3`).

**Still open after Phase 3:** editor layout at accessibility text sizes (Phase 3 captures are at the
default size; rows were verified at AX sizes in Phase 1), `SummaryVC` + Swift Charts (Phase 4),
export/import and cleanup — including moving `ChoreType+CoreDataProperties.swift` in from the repo
root (Phase 5).

## 8. Phase 4 — what changed (2026-12-11)

**Decisions.** The summary is a code-built screen pushed from a nav-bar button — the old `SummaryVC`
stub was dead code that was never registered in the project or any storyboard, so it was rewritten
outright rather than wired into `Main.storyboard`. Stats math is pure (`SummaryStats.swift`, no Core
Data), mirroring the `ChoreStatusCalculator` precedent. The Phase 2 model fields (`intervalDays`,
`sortIndex`, `dueDate`, `archivedAt`) were already declared in `ChoreTracker2`, so Phase 4 adds no
fields — it proves the migration instead. The migration check seeds a **temporary** store with the
original `ChoreTracker` model and reopens it with the current model: v1 → current is the only upgrade
a real user can experience, because the shipped App Store build wrote v1.

**Deviation from the checklist:** the chart is UIKit-drawn, not Swift Charts. Six configurations
were captured on the iOS 27.2 simulator: a horizontal `BarMark` chart renders each category label
*above* its bar row (a list style that goes cramped at nine-plus chores) regardless of axis, scale,
mark, or hosting configuration; vertical columns render correctly but rotate/truncate long chore
names; `RectangleMark` places labels classically but is position-based rather than extent-based, so
it cannot draw "count as bar length". The UIKit bar rows below give the classic name-left /
bar-right layout on every supported iOS version, size from content, and keep Dynamic Type, dark
mode and accessibility fully under the app's control. Swift Charts stays available if the Phase 6
SwiftUI migration ever revisits this.

| File | Change |
| --- | --- |
| `SummaryStats.swift` (new) | `SummaryPeriod` (week/month windows), `ChoreSummaryRow: Identifiable`, and the per-chore math: count in window, share of completions, current streak, best streak, last-done elapsed time. Pure — no Core Data, no UIKit. |
| `SummaryVC.swift` (rewritten) | Week/Month segmented control (selection persisted under `"SummaryVC.period"`), overview card ("N chores done this week/month · across D days · C chores"), the chart card, and one row per chore. The table header is **frame-driven** (`translatesAutoresizingMaskIntoConstraints` left true + `.flexibleWidth` + re-measure in `viewWillLayoutSubviews` on width change): with translation disabled the header collapsed to the content's intrinsic width (275 pt inside a 402 pt table). |
| `SummaryChoreCell.swift` (new) | Name + count on one line, meta line "share · streak · last done" beneath; stacks at accessibility sizes. Setup lives in the designated initializer — a programmatically registered cell never gets `awakeFromNib`. |
| `MigrationCheck.swift` (new, whole file inside `#if DEBUG`) | Seeds a temp `.sqlite` in `FileManager.default.temporaryDirectory` with the v1 model, closes it, reopens with the current model, and asserts 10 facts (types/names/mostRecent survived; `intervalDays`/`sortIndex` defaulted to 0; `archivedAt`/`dueDate` nil; events/dates/notes/type links survived). A report screen lists each result; launch argument `--debug-migration-check`. Never touches the real store. |
| `MainVC.swift` | "Summary" bar button (`chart.bar`, rightmost of the three) pushes `SummaryVC`. |
| `SceneDelegate.swift` | Routes `--debug-migration-check` to the report screen. |
| `project.pbxproj` | The four new files registered (classic project, no synchronized groups). |
| `ChoreTrackerUITests.swift` | `testSummaryScreen` (waits for the overview, **taps Week explicitly** — the persisted period made the test order-dependent on whatever ran before) and `testStoreMigrationCheck` (launches with `--debug-migration-check`, waits for the report). |

**Verification**
- Debug and Release builds succeed; the only warnings are pre-existing (storyboard "Plain Style",
  AppIntents metadata, unused `left`/`right` from the Phase 2 sort comparator).
- Release exclusion proven at binary level: 0 `--debug-migration-check` / "Migration check" strings
  in the Release binary vs 3 in the Debug build's `ChoreTracker.debug.dylib` (Xcode 15+ Debug puts
  app code in the dylib, so the 58 KB main binary is the wrong place to look).
- The app bundle carries both model versions (`ChoreTracker.momd`: `ChoreTracker.mom`,
  `ChoreTracker2.mom`, `ChoreTracker2.omo`); `ChoreEvent`'s hash is identical across versions and
  `ChoreType`'s differs, exactly as the added fields require.
- Migration report on screen: "Migration check passed", 10/10 ✓.
- `./Scripts/run-ui-tests.sh` → **4/4 passing** on iPhone 18 Pro / iOS 27.2 (build 24B8117),
  including both new tests; `testSummaryScreen` re-verified passing in dark mode.
- Light and dark captures: overview counts consistent with the rows (5 completions → 40/20/20/20
  shares), chart bars proportional to counts (2:1), all text legible; no constraint-satisfaction
  log lines.

**Still open after Phase 4:** editor layout at accessibility text sizes, export/import, and
cleanup — deleting `ChoreTypeCell.swift` and moving `ChoreType+CoreDataProperties.swift` in from
the repo root (Phase 5).
## 9. Phase 5 — what changed (2026-12-11)

**Decisions.** The backup is schema-versioned JSON (`schemaVersion = 1`), pretty-printed with sorted
keys so two exports of the same store are byte-identical. Dates ride as JSON *numbers* (seconds since
Apple's reference date) rather than ISO strings: the default `.deferredToDate` strategy round-trips a
`Double` exactly, so a sub-second timestamp survives the trip an ISO string would truncate. The
event→type link is a `typeIndex` into the file's own `choreTypes` array, resolved at encode time by
object identity — two chore types may share a name, and legacy type-less events import back
type-less. Import is atomic: decode and validate before anything is presented or deleted, then one
save with rollback on failure, so a damaged or foreign file is refused with a reason and the store
can never end up half-wiped. The replacement confirmation names both sides' counts first.

The round-trip proof is a debug-only screen (`--debug-backup-roundtrip`), following the
`MigrationCheck` pattern: export the live store → wipe it → import the file back through the same
code the Import button uses → report PASS/FAIL on screen. Because the import is atomic, a failing
check cannot damage the store it runs against.

The logic tests target pure functions only — `ChoreStatusCalculator`, `getElapsedInterval`,
`SummaryStats`, and the backup encode/decode + comparators. The Core Data object graph is covered
end-to-end by the UI tests and debug screens instead of being rebuilt on stand-in data. The new
`ChoreTrackerLogicTests` target hosts in the app (`TEST_HOST`) and the whole suite runs in ~30 ms.

Cleanup: `ChoreTypeCell.swift` deleted (Phase 0 flagged it dead), `ChoreType+CoreDataProperties.swift`
moved in from the repo root, and of the seven font files only `LeagueGothic-Regular.ttf` survives —
the nav-title face — with `UIAppFonts` trimmed to match.

Accessibility: the four light-mode chip colors were darkened so chip text on the 15% tint clears
4.5:1 (they measured 3.39–4.34 before; 4.84–4.90 after). The swipe-to-done action gets its own
`DoneSolid` token: white on the chip green is fine in light mode but was 1.70:1 on the dark-mode
value, so the solid surface carries a darker pair (5.16:1 in dark now). The editor's notes text view
gets an `accessibilityLabel` matching its visible "Notes:" label. Home-row VoiceOver order was
audited and deliberately left as-is: it matches the visual layout (name → Done button → chip →
elapsed → note), the row tap navigates, swipe actions are exposed to VoiceOver automatically, and
the long-press editor stays reachable through the Manage sheet.

| File | Change |
| --- | --- |
| `ChoreBackup.swift` (new) | `ChoreBackupFile` / `ChoreBackupType` / `ChoreBackupEvent` Codable DTOs (`Equatable` for tests), `encode`/`decode` with deterministic ordering (types by manual index then name, events by date with undated last), sub-second-safe date encoding, and the store extension: `exportBackupData()` and `importBackupData()` (validate-first, replace-all, one save, rollback). Refuses files from a newer schema version instead of half-importing. |
| `BackupRoundtripCheck.swift` (new, whole file inside `#if DEBUG`) | The export → wipe → import harness and its report screen; seeds the first-launch defaults when the store is empty; launch argument `--debug-backup-roundtrip`; runs on the main queue after the store's async load (Core Data contexts are not thread-safe). |
| `ManageChoresVC.swift` | Backup section: "Export Backup…" writes the JSON file and hands it to the share sheet; "Import Backup…" opens the document picker (`asCopy`), decodes + validates, waits out the picker's dismissal animation, then confirms with both sides' counts before replacing. Rows carry accessibility identifiers; chore rows carry a name-based one because `UIListContentConfiguration` text views are double-exposed in the AX tree. |
| `ChoreStore.swift` | `sortIndexAssignedKey` opened from `private` to internal (the import marks order as explicitly assigned); `presentStoreError` gained a defaulted `title:` so backup failures can say "Couldn't export your backup" while existing call sites are untouched. |
| `SceneDelegate.swift` | Routes `--debug-backup-roundtrip` to the harness screen (after the migration check, before the debug verification screen), touching the store first so its async load starts. |
| `Theme.swift`, `Assets.xcassets` | Light-mode `Overdue`/`DueToday`/`Accent`/`Done` darkened (chip text on tint now ≥ 4.84:1); new `DoneSolid` color set for surfaces carrying a white foreground (swipe-to-done background). |
| `MainVC.swift` | The swipe action's background is `Theme.doneSolid` (white-on-chip-green measured 1.70:1 in dark). |
| `ChoreDetailsVC.swift` | `notes.accessibilityLabel = "Notes"`. |
| `ChoreTrackerLogicTests/` (new) | Four test files, 39 tests: status calculator (interval vs explicit due date, section titles, VoiceOver phrases), elapsed intervals (pluralization, the 52-day weeks ceiling, calendar months/years), summary stats (streaks on whole calendar days, week/month window boundaries), backup (sub-second round trip, nil-field survival, foreign/newer-schema refusal, deterministic ordering). |
| `Scripts/run-logic-tests.sh` (new), `ChoreTrackerLogicTest.xcscheme` (new) | The logic suite's runner and shared scheme. |
| `project.pbxproj` | Hand-registered (classic project, no synchronized groups): the two new app files, the whole logic-test target (native target, build phases, dependency on the app, Debug/Release configurations), the moved `ChoreType+CoreDataProperties.swift` path, and removal of the six dead font references. |
| `ChoreTrackerUITests.swift` | Four new tests: `testBackupRoundtripCheck` (the harness reports "Backup round-trip passed"), `testDarkModeLaunch` (`--debug-appearance=dark` through the whole core flow), `testManageChoresAddAndDelete` (self-healing: clears leftovers from failed runs, scrolls to rows below the fold, adds, deletes, dismisses), `testEditorDoneDismissesSheet` (one tap on Done). Dismissal assertions poll `isHittable` — a button that merely exists behind a page sheet proves nothing. |
| Deleted / moved | `ChoreTypeCell.swift`, six font files (Junction ×3, League Gothic variants ×3); `ChoreType+CoreDataProperties.swift` moved from the repo root into `ChoreTracker/`. `SummaryVC` needed no deletion — Phase 4 rewrote it. |

**Verification**

- `xcodebuild build -configuration Debug` → SUCCEEDED, with zero warnings in any Phase-5-touched
  file (the remaining warnings are pre-existing: MainVC's unused `left`/`right`, the storyboard's
  "Plain Style" navigation item, AppIntents metadata).
- `xcodebuild build -configuration Release -destination 'generic/platform=iOS Simulator'` →
  SUCCEEDED. Debug-code exclusion verified against the Release binary: zero occurrences of
  `--debug-backup-roundtrip`, `--debug-migration-check`, `--debug-verification`,
  `--debug-appearance=`, `--debug-content-size=` and their screen titles — while the Debug
  `ChoreTracker.debug.dylib` contains them (Xcode 15+ puts app code in the dylib, so the Release
  main binary is the only meaningful check). Production backup strings ("Couldn't export your
  backup", "ChoreTracker-Backup-", "Import Backup") are present in Release, and `DoneSolid` is
  compiled into `Assets.car` (assetutil ×2).
- UI suite: `./Scripts/run-ui-tests.sh` → **8/8 green in light** and **8/8 green in dark**
  (`simctl ui … appearance dark` + relaunch), both EXIT:0. The suite grew from 4 to 8 tests.
- Logic suite: `./Scripts/run-logic-tests.sh` → **39/39 green** in 0.033 s.
- Constraint-conflict gate: after a fresh launch, `log show … | grep -c "Unable to simultaneously
  satisfy"` = **0**.
- Legibility numbers: light-mode chip text on the 15% tint measured 3.39–4.34 before the fix and
  4.84–4.90 after (Overdue / DueToday / Accent / Done); dark chips measure 6.79–10.52; white on
  `DoneSolid` measures 6.06 light / 5.16 dark. Home screenshots pixel-sampled in both appearances
  confirm the chips render as computed (light chip region averages (214, 221, 234) — blue tint with
  accent text; dark (26, 38, 61)).
- Screenshots, all reviewed: home in light/dark × default/ax-xxxl; the Manage sheet showing the
  Backup section in light/dark × default/ax-xxxl (captured through a scratch-copy throwaway test
  plus a host-side marker watcher, since the sheet is taps deep); the editor in light/dark; the
  summary screen in light/dark. AX-size rows stack as designed, Backup subtitles wrap legibly, and
  nothing overlaps or disappears in either appearance.
- Known cosmetic limits at ax-xxxl, recorded rather than fixed: single-line text truncates with an
  ellipsis when it cannot fit — the home elapsed label ("3 min…", a pattern since Phase 2) and the
  new Backup row titles. All type still scales and wraps where the layout allows it; letting those
  lines wrap at accessibility sizes is optional Phase 6 polish.

**Still open after Phase 5:** everything §2 left unbuilt is now scheduled in §3 — Phase 6 (AX-size
wrapping + the quick-action identifier audit), Phase 7 (CSV companion + reset all data), Phase 8
(home-list search/filter), Phase 9 (local notifications), and Phase 10 (decision 1's SwiftUI
migration, renumbered when the plan was extended).

## 10. Editor keyboard-clipping fix (2026-12-11)

**Report:** on the Add/Edit Chore sheet in dark mode with the keyboard open, the line being
typed was clipped — the notes box's top edge and the "Notes:" label were pushed out from under
the sheet's bar, and the first line's glyph tops were cut off.

**Root cause:** the editor's keyboard handling re-scrolled the **Save button** into view on
`keyboardDidShow` and on every layout pass while the notes box was first responder
(`scrollSaveIntoView`). The form is taller than the keyboard-adjusted viewport, so scrolling
Save up pushed the top of the notes box — the line the user is reading — under the bar. The
keyboard lift itself worked; the re-scroll target was wrong.

**Fix (`ChoreDetailsVC.swift`):** `scrollSaveIntoView` became `scrollTypingLineIntoView` — while
the notes box is first responder it scrolls the **caret line** (`notes.caretRect(for:
range.end)`, inset by a small margin) into the visible area instead of Save. Notes are
single-line by design (the delegate rejects newlines), so the caret always marks the typed line.
All three call sites moved together (`keyboardDidShow`, `viewDidLayoutSubviews`,
`textViewDidBeginEditing`); the gating (first responder + window attached) is unchanged, so the
date and chore pickers still never yank the content. Accepted trade-off: while typing, Save can
sit below the keyboard — dismissing the keyboard (Return) grows the viewport back and Save
returns; manual scrolling is never fought because re-scrolls only run during layout passes.

**Regression test:** `testEditorKeepsTypingLineVisible` (committed UI suite) — opens the editor,
types in the notes box, and asserts the box stays between the sheet's bar and the keyboard
(`notes.frame.minY >= bar.frame.maxY - 1` and `notes.frame.maxY <= keyboard.frame.minY + 1`).

**Verification:**
- The user's exact scenario reproduced through the scratch-copy harness (home row → detail →
  Add → editor, type "Cleaned the toilet", marker-watcher screenshot): in dark and light the
  typed line is fully visible with caret, the box's top border is intact, the "Notes:" label
  shows, and nothing overlaps the keyboard.
- UI suite **9/9 green** light (255.205 s) and **9/9 green** dark (255.357 s), both EXIT:0.
- Regression test also green on the smallest available iPhone (iPhone 17e, 34.0 s) and on iPad
  (A16, 18.2 s) — the caret scroll is computed from the live layout, so it adapts to any
  viewport. The app is portrait-only on iPhone, so landscape/split-keyboard geometry cannot
  occur.
- Logic suite **39/39 green** in 0.033 s, EXIT:0.
- Debug build OK; fresh-launch constraint-conflict grep = **0** — filtered by process, because
  the bare predicate self-matches the `log show` command's own audit line (a count of 1 with no
  ChoreTracker entries is that self-match, not a conflict).

## 11. Home nav bar redesign — left-aligned title, actions grouped right (2026-12-12)

**Report:** on iPhone 17-class screens (402 pt) the home title truncated — "MyChoreTracker"
rendered as "MyChoreTr…". The bar crowded four actions and the title into one row.

**Root cause (measured on the iPhone 17 simulator):** "MyChoreTracker" needs 101 pt in League
Gothic 23 pt, but only ~76 pt was left between the "Manage" text pill (96 pt, leading side) and
the three-icon group (170 pt, trailing side). Moving a button between sides frees nothing — the
title's room depends on the *sum* of both sides' widths — so the fix had to shrink an item or
move the title.

**Fix (`MainVC.swift`, branch `next-updates`):** all four actions now share the trailing side.
"Manage" became an icon button (`slider.horizontal.3`, `accessibilityLabel` "Manage" — the UI
suite's `app.buttons["Manage"]` query still matches), and `rightBarButtonItems` runs
`[add, sort, summary, manage]` because the bar renders the array right-to-left, painting
Manage, Summary, Sort, + left-to-right. The title gets `titleAlignment = .leading` behind an
`if #available(iOS 27.2, *)` guard: native left alignment on current iOS, centered-but-fitting on
older systems (nothing sits to its left there anymore). Alternatives considered and rejected:
large-title masthead (bigger visual change, costs vertical space), shrinking the title font
(≤17 pt to fit — unreadable at SE-class), shortening the string ("ChoreTracker" alone is still
83 pt, too wide for the old layout).

**Verification:**
- iPhone 17 (402 pt): title starts at the leading margin (16.7 pt) at its full 100.3 pt width,
  no ellipsis; 42 pt of clearance to the action group; icon order confirmed visually.
- The action group is content-sized (227 pt) and screen-independent: extrapolates to ~30 pt
  clearance at 390 pt (iPhone 17e) and ~15 pt at 375 pt (SE-class).
- UI suite **9/9 green** (iPhone 18 Pro).
- The pre-27.2 fallback (centered title) is reasoned, not measured — only the iOS 27.2 runtime
  is installed. Centered with no leading items, the title has ~116 pt of space at 375 pt against
  the 101 pt it needs.

## 12. Phase 6 — what changed (2026-12-12)

**Scope (§3):** wrap rather than ellipsize the home row's meta line and the Manage sheet's row
titles at AX sizes, following `ChoreCell`'s existing `isAccessibilityCategory` toggle rather than
inventing a second mechanism; make the quick-action identifier coupling explicit.

**`ChoreCell.swift`:** new `applyContentSizeLayout()` — from the accessibility sizes on, the row
name wraps (`numberOfLines = 0`), the chip-and-elapsed meta stack switches from horizontal to
vertical, and the elapsed time wraps too; regular sizes keep the single-line layout. A
`contentSizeRegistration` (`registerForTraitChanges([UITraitPreferredContentSizeCategory.self])`)
re-runs it when the size changes — the same idiom `SelectedChoreCell` and `SummaryChoreCell`
already use. The existing `.defaultLow` meta bottom pins let the wrapped pair grow the row under
`automaticDimension` without fighting it.

**`ManageChoresVC.swift`:** in `configure`, the row configuration's `textProperties` and
`secondaryTextProperties` get `numberOfLines = 0` at accessibility sizes (single-line at regular
sizes), and a `registerForTraitChanges` reloads the table so an in-sheet size change reflows
live. Long chore names and the backup rows' subtitles now wrap instead of ellipsizing.

**`SceneDelegate.swift`:** the quick-action type literal (`QuickAction.addChoreEventType`) gains a
DEBUG-only audit — `auditShortcutTypesInInfoPlist()`, run at scene connect, asserts the constant
and `Info.plist`'s `UIApplicationShortcutItems` agree in both directions (a declared type with no
handler would do nothing; a handler with no declaration would never appear). A bundle-id change
that desyncs them now fails loudly in Debug; `testQuickActionOpensAddScreen` stays the release
guard.

**Verification (accept per §3):**
- Throwaway screenshot harness (reverted after the run; copy kept in the scratch dir) captured
  home + Manage at ax-xxxl in light and dark: the 39-character chore name wraps to three lines,
  the "Due in 12d" chip and elapsed line are fully visible, and no meta or row title ellipsizes
  in either appearance. Backup-row titles keep their label-internal "…" on one line; the Export
  subtitle wraps to three lines. The only ellipsis left in the captures was the nav title —
  fixed in §13.
- UI suite **9/9 green** light (256.2 s) and **9/9 green** dark (255.2 s); the quick-action test
  green in both runs (127.8 s / 127.7 s).
- Logic suite **39/39 green** in 0.022 s, EXIT:0.
- Constraint-conflict grep = **0** after fresh normal and ax-xxxl launches (bare predicate over
  `log show --last 30s --style compact`; log liveness confirmed — 117 CoreSimulator lines in the
  same window).

## 13. Nav title scaling fix — pin the bar's metrics (2026-12-12)

**Report:** Phase 6's captures showed the home title still truncating at ax-xxxl ("MyChoreTra…")
even though every row and chip now wraps. The bar's own metrics scale with the text size, and the
squeezed title was the last ellipsis on the home screen.

**Root cause (measured on iPhone 17 and iPhone 17e simulators, pixel-profiling the captures):**
at the accessibility sizes the nav bar scales two things at once — the inline title (~1.19×,
23 → ~27 pt, so "MyChoreTracker" grows from 101 pt to ~119 pt) and the four-action pill
(227 → 254 pt as the icons grow ~22–25%). The title's room shrinks to ~100 pt on the 402 pt
iPhone 17 and ~91 pt on the 390 pt iPhone 17e, so it truncates on both. A fixed 23 pt title
(~104 pt with bearings) would still truncate while the pill grows — both effects had to go.

**Fix (`MainVC.swift`, `Theme.swift`):** the nav bar is chrome, not content — pin its metrics.
`MainVC.viewDidLoad` sets `navigationController?.navigationBar.traitOverrides.preferredContentSizeCategory
= .large` (public API, iOS 17+), so the title and the action buttons keep their design sizes at
every Dynamic Type setting while the list content keeps scaling. `Typography.navTitle` drops its
`UIFontMetrics` wrapper for the plain 23 pt League Gothic face — the scaling was computed once at
launch at the default size (a no-op) and no longer describes the behavior. Rejected alternatives:
pinning each button's symbol configuration (stops the pill's growth but not the title's — the
17e would still truncate); a custom `titleView` (loses native `titleAlignment` and risks the
suite's 18 `navigationBars["MyChoreTracker"]` queries); shrinking the base font below design
size.

**Verification:**
- Post-fix captures (iPhone 17 + iPhone 17e, light + dark, default + ax-xxxl): the nav band is
  pixel-identical between the default and ax-xxxl launches; the title renders its full
  100.0 × 21.3 pt (the 23 pt face, unscaled) on both devices, the pill stays 227 pt, and the
  title-to-pill clearance is 42 pt (402 pt screen) / 30 pt (390 pt) — at every text size.
- Sibling bars checked at ax-xxxl with a throwaway harness (reverted): SelectedChoreVC's title
  is the chore's name and fits (one trailing button; even the longest seeded name is ~202 pt
  against ~300 pt of room), "Add/Edit Chore" fits, and "Manage Chores" fits (Phase 6 captures) —
  the pin stays scoped to the home bar, where the four-action pill and the long app title meet.
- UI suite **9/9 green** (iPhone 18 Pro, 263.4 s); logic suite **39/39 green** (0.020 s);
  constraint-conflict grep **0** after fresh normal and ax-xxxl launches.
- Noted while checking siblings (out of this fix's scope, candidates for a future polish pass):
  at ax-xxxl SelectedChoreVC's summary header lines and the editor's "Date Completed" label
  clip at the screen edge instead of wrapping — content labels on screens Phase 6 didn't cover.

## 14. Phase 7 — what changed (2026-12-12)

**Scope (§3):** the CSV companion export beside the JSON backup — both files shared from the same
Manage-sheet section — plus a destructive "Reset all data…" that names both sides' counts, says
up front it cannot be undone, wipes through `ChoreStore`, and lands on the Phase 2 empty state.
No re-seed afterwards: the seed list is first-launch only.

**`ChoreCSV.swift` (new):** `ChoreCSV` renders the store as two documents —
`ChoreTracker-Types-<date>.csv` (`Name,Interval Days,Archived`) and
`ChoreTracker-Events-<date>.csv` (`Date,Chore,Notes`) — ISO 8601 local-time dates, RFC 4180
quoting, one trailing newline per document. `ChoreStore.exportCSVFiles()` writes both into the
temporary directory ordered by the same comparators as the JSON backup (`ChoreBackup.typeOrder` /
`eventOrder`), so the two formats describe the store identically. The CSV is deliberately lossy
and not a restore path — the JSON file stays the restore path.

**`ManageChoresVC.swift`:** the Backup section grows to three rows — JSON export, CSV export (new
`exportCSVRow`), import — and `exportCSV()` shares both CSV URLs through one share sheet. A new
always-last "Data" section holds one red destructive row (`resetAllDataRow`): "Reset all data…"
confirms with both sides' counts ("Deletes 12 events and 8 chore types. This can't be undone."),
destructive "Reset" beside "Cancel"; confirming wipes via `ChoreStore.resetAllData()`, notifies
home through `onChanges`, and closes the sheet through `presentWhenReady` once the alert's
dismissal settles, so the user lands on the empty state. `isActionSection` keeps both action
sections free of delete controls.

**No-re-seed (`ChoreStore.swift`, `ChoreBackup.swift`, `MainVC.swift`):** seeding was
emptiness-based, so a bare wipe would have been re-seeded on the next launch. The new
`ChoreStore.dataInitializedKey` flag — set by seeding, by import (even an empty backup), and by
reset — gates `seedIfNeeded`: an empty store is seeded only as a first launch, never as the
aftermath of a deliberate choice. `resetAllData()` deletes every event (including the type-less
legacy entries) and every chore type in one save, rolling back on failure; no undo by design,
matching the import confirmation's "This can't be undone."

**Latent empty-state bug the acceptance test caught (`MainVC.swift`):** the Phase 2 empty state
had never actually rendered — the suite only ever ran against a seeded store, and the reset test
was the first to empty one. `makeEmptyStateView`'s container never set
`translatesAutoresizingMaskIntoConstraints = false` (every subview it builds does), so its zero frame stayed
locked and the safe-area pins could not size it: `updateEmptyState` flipped `isHidden` on a 0×0
view. One line fixes it; the empty state now renders centered in both appearances (verified by
probe — frame `(0, 116, 402, 724)` — and by light/dark captures).

**Tests:** `ChoreCSVTests.swift` (new, 10 tests) pins the headers to the documented columns,
escaping, date format, nil handling, and document shape. `testResetAllDataShowsEmptyState` (new
UI test) covers the acceptance path: add → the confirmation names counts and says it cannot be
undone → cancel keeps everything → confirm → empty state → relaunch does not re-seed. (Its
warning predicate matches `'be undone'` — an apostrophe inside an NSPredicate quoted literal
would end it.)

**Verification (accept per §3):**
- Reset requires the confirmation and says up front it cannot be undone — the test asserts both
  the counts and the wording; cancel was proven to keep the data.
- After reset the home list shows the empty state — asserted by the test, and captured in light
  and dark (icon, "No chores yet", "Add Chores" all legible).
- A UI test covers add → reset → empty — `testResetAllDataShowsEmptyState`, including the
  no-re-seed relaunch check.
- The CSV header matches the documented columns — pinned by the logic tests.
- Both test scripts green: UI suite **10/10** (289.3 s, iPhone 18 Pro, on a fresh install so the
  suite starts from the seeded baseline); logic suite **49/49** (0.025 s).
- Constraint-conflict grep **0** after a fresh launch onto the emptied store — the empty-state
  constraints now solve live; log liveness confirmed (225 CoreSimulator lines in the window).

## 15. Phase 8 — what changed (2026-12-12)

**Scope (§3):** live search/filter on the home list — a search field that narrows the chore list by
name and note-preview text as it types, composes with the section/sort model, and has a no-match
state distinct from the never-seeded empty state.

**Placement — a persistent field below the nav bar (`MainVC.swift`):** the spec left the choice open
(nav-bar search controller vs. pull-down). Both were rejected against the current bar: §13 measured
only ~30 pt of title clearance beside the four-action pill on the narrowest supported screen
(iPhone 17e), so a fifth bar button — or a search controller sharing the bar — would push
"MyChoreTracker" back into truncation at the accessibility sizes. A `UISearchBar` pinned below the
bar (the table re-pinned beneath it) leaves the bar's title and pill untouched at every text size,
keeps the feature discoverable rather than behind a pull-down gesture, and stays reachable by a UI
test without a gesture. The storyboard's table-top constraint (pinned to the deprecated top layout
guide) is replaced so the search field owns the space above the list.

**Filtering is in memory, not an FRC predicate:** the plan's wording ("an `NSPredicate` on the
existing `NSFetchedResultsController` fetch") is stale — `MainVC` has no fetched controller; the
list is a plain fetch grouped into derived sections. So `reloadSections` narrows the fetched list
before grouping: a chore matches when its name, or the note preview (the most recent event's
`notes`), contains the trimmed, lowercased query. Filtering ahead of grouping means a section whose
rows all filter out collapses for free, the sort order is untouched, and an empty query is exactly
the full list — so section/sort behavior with no search is unchanged. The list is small and the
notes live on events, not the type, so in-memory matching keeps the grouping logic in one place.
Typing reloads the same table in place — no controller swap, no flash.

**No-match state vs. empty state:** `updateEmptyState` now distinguishes the two by the store's
active-chore count. A store that holds no chores at all keeps the Phase 2 prompt ("No chores yet" →
"Add Chores"); a store with chores but a search that matched nothing shows "No chores match
"…"" with a "Clear Search" action that empties the field and restores the list. The one button
dispatches through `emptyStateTapped` on whichever case the empty state set.

**VoiceOver:** the match count is announced once typing settles (a 0.6 s debounce cancels the prior
announcement), so VoiceOver hears "N chores match "…"" instead of a message per keystroke, via the
standard `UIAccessibility.post(_:argument:)` announcement path.

**Suite hygiene (`Scripts/run-ui-tests.sh`):** the script overwrote the install, which preserves the
app container — and the reset test empties the store mid-run under the no-re-seed flag, so a second
consecutive run would have started from an empty list and failed the seeded-cell assertions. The
script now uninstalls before installing, so every run starts from the fresh, seeded baseline.
(Phase 7's green run only passed because the container had been uninstalled by hand beforehand.)

**Tests:** `testFindChoresBySearch` (new UI test) covers the acceptance path — search the seeded
"Vacuum", assert exactly one row remains and that it is Vacuum; a junk query shows the no-match
state with the clear action; clearing restores the full list. It is named to run before
`testResetAllDataShowsEmptyState` alphabetically (F < R), so the store still holds the seeded chores
it searches for. One trap: the focusable element XCUI reaches is the bar's `searchTextField`, not
the bar — the identifier must be set on `searchTextField` or the `searchFields["choreSearchField"]`
query matches nothing.

**Verification (accept per §3):**
- Typing narrows the list without a reload flash — in-place `reloadData` over the same table; the
  test asserts the one-row result live.
- Section/sort behavior is unchanged with an empty query — an empty query returns the full list
  through the same grouping/sort path; the pre-existing tests (which never search) still pass.
- A UI test searches one seeded name and asserts exactly one row — `testFindChoresBySearch`
  ("Vacuum" → 1 row).
- VoiceOver announces the filtered count — debounced announcement posted; UI tests run without
  VoiceOver, so speech itself is not captured by the suite (mechanism is the standard path).
- Both test scripts green: UI suite **11/11** (302.7 s, iPhone 18 Pro, fresh install); logic suite
  **49/49** (0.022 s).
- Constraint-conflict grep **0** after the suite; log liveness confirmed (1023 CoreSimulator lines
  in the window). The re-pinned table solves cleanly.
- Narrowest-screen check (iPhone 17e, 390 pt): title untruncated beside the pill, search field below
  the bar, list normal — no truncation, overlap, or clipping.

## 16. Empty-store guard: guide to Manage Chores before logging an event (2026-12-12)

**Why:** recording a chore event needs a chore type to record against. With an emptied store —
after a reset, say — the home "+" and the Home Screen quick action opened the editor with an empty
type picker: a dead end with no way forward. The user should be guided to Manage Chores, where
chore types are added, instead. Scheduled before Phase 9 as a prerequisite.

**The guard (`MainVC.swift`):** both home-screen entry points for a new, unscoped event go through
`presentAddEventOrGuideToManage()`: the nav-bar "+" and the quick action (the scene delegate now
routes through the home screen rather than presenting the editor itself). It checks
`activeChoreCount` — the same value the empty state keys off — so the guard fires exactly when the
home list shows "No chores yet". With no active chore types it shows a guidance alert ("No Chore
Types Yet": recording a chore needs a chore type), whose "Manage Chores" action opens the Manage
sheet; the sheet opens through `presentWhenReady` so the presentation never collides with the
alert's dismissal. With chore types present the editor opens as before. The row long-press and the
`SelectedChoreVC` add path are scoped to an existing chore and are deliberately not guarded — that
chore type exists by definition.

**Identifiers:** the nav-bar "+" carries `addEventButton` so the UI test can tap it unambiguously
(the system "+" label is shared with the Manage sheet's add button).

**Test:** `testRecordingNeedsAChoreTypeFirst` — with the seeded store the home "+" opens the editor
(the guard stays out); after a reset it guides to Manage Chores instead of the dead-end editor, and
the guidance's action opens the sheet. It resets inline, so it is self-contained, and sorts
alphabetically after the quick-action test (which needs the seeded list) and before the reset test
(which tolerates an emptied store). The quick-action test also proves the guard does not misfire on
a cold launch: `activeChoreCount` is current by the time the deferred quick-action block runs,
because `viewDidLoad` seeds and reloads first.

**Verification:** UI suite **12/12** (321.7 s, iPhone 18 Pro, fresh install); logic suite **49/49**
(0.033 s). Constraint-conflict grep **0** (527 CoreSimulator lines of liveness in the window).

## 17. UI suite runtime: profiling the quick-action test, accepted as-is (2026-12-12)

**Question:** the UI suite had grown to ~5.4 min. Could the wait/poll constants in the tests be
trimmed to speed it up? Measured before deciding — the answer is no, and this section records why
so the question is not re-litigated.

**The data (12-test suite, 321.7 s):** `testQuickActionOpensAddScreen` alone is **127.7 s — 40% of
the suite**. The next slowest: Manage 32.4 s, Reset 31.0 s, LaunchAndAdd 29.0 s, the empty-store
guard 23.3 s; the remaining seven are 6.9–15.5 s. The logic suite is 49 tests in 0.03 s.

**Why trimming the constants cannot help:** every `waitForExistence(timeout:)` in the suite is an
early-exit ceiling — it returns the moment the element appears (~1 s in practice), so lowering a
timeout changes nothing on a passing run; it only makes a broken run fail sooner, and invites false
failures on a slow machine. The `usleep` values are poll intervals inside loops that exit on
success, and the per-iteration cost is the XCUI query round-trip, not the sleep. The only
always-paid delays are the 1.2 s keyboard-settle in `testEditorKeepsTypingLineVisible` and the
0.6 s alert-dismissal beat in the reset test — both exist to avoid tap/layout races.

**Profiling the quick-action test:** a throwaway instrumented harness (a timestamp at every stage,
run standalone via `-only-testing`) shows where the time goes:

| Stage | Cost |
| --- | --- |
| `terminate()` + wait for notRunning | ~0.01 s |
| Icon poll (exists + hittable on iteration 0) | ~1.25 s |
| `icon.press(forDuration: 1.5)` | **~61.8 s** |
| Quick-action menu button found | ~1.1 s |
| `buttonItem.tap()` | **~61.1 s** |
| Editor nav bar (suite context, by subtraction) | ~2.4 s |

XCTest's own log explains the two 60-second gestures: each blocks on **"Wait for
com.apple.springboard to idle"** plus accessibility-hierarchy resolution, which times out at ~60 s
because the hierarchy cannot be fetched (`kAXErrorServerNotFound` for the remote process). The same
window carries the runtime's warning that `UIAccessibilityLoaderWebShared` is implemented in both
the WebCore and WebKit accessibility bundles — "may cause spurious casting failures" — an iOS 27.2
simulator-runtime defect. The cost is inside XCUI's SpringBoard interaction; test code cannot
shorten it. (Caveat: in the standalone profiling run the editor never appeared inside its 20 s
window — a cold, freshly-installed app launches slower than the warmed-up app the suite runs
against. The suite context is consistent: 127.2 s / 127.7 s across runs.)

**Decision: accept as-is** (2026-12-12). The test is the only coverage of the Home Screen
quick-action path, and the slowness is a simulator/XCUI artifact, not app or test-logic cost. No
constants were changed; chasing the runtime defect was judged out of scope for app code. Day-to-day
development uses `-only-testing` for targeted runs; the full suite is the occasional verification
gate (~5.4 min), not a per-change one.

## 18. Phase 9 — what changed (2026-12-13)

**Scope (§3):** local notifications, on-device only — a Reminders section in the Manage sheet
(daily overdue digest toggle + time, per-chore due-reminder toggles, shared reminder time), the
permission prompt on the first toggle-on and never at launch, rescheduling from `ChoreStore`'s
save path, pure scheduling functions under test, and a debug screen listing pending
notifications.

**Decisions.** The scheduling decisions live in `NotificationPlan` — pure functions, no
`UNUserNotificationCenter`, no Core Data — so `ChoreTrackerLogicTests` pins them without a
simulator, exactly the `ChoreStatusCalculator` precedent. `ReminderScheduler` is the single
reschedule path: `ChoreStore.save()` calls `sync()` after every successful write, and the
settings rows call it after a toggle or a time change; each sync cancels everything pending and
rebuilds from the current store state, so a notification can never outlive the fact that
scheduled it (a Done, an edit, an archive, a reset, or an import all reschedule without any
screen remembering to). The digest count comes from the same `ChoreStatusCalculator.status`
the home list's Overdue section uses, so a digest can never disagree with the list it
summarizes. Authorization is requested in exactly one place — the first toggle-on — and a
denied status leaves the toggle off and points at Settings, so the toggle never lies about
its state.

**Deviation from the checklist:** per-type reminders share one "Due Reminder Time" row instead
of a time per chore. The plan's "that type's chosen hour" would need a second control on every
per-chore row; one shared time keeps the sheet one tap per chore, and the hour is still
user-pickable. Per-type rows appear only for scheduled types (`intervalDays > 0`) — a type
with no interval has no due date, so its toggle would promise nothing. Per-type identifiers
are name-keyed (the same key the sheet's rows use), so a rename retires the old reminder; two
types sharing a name share one reminder — the backup's name-collision edge, here too.

| File | Change |
| --- | --- |
| `NotificationPlan.swift` (new) | The pure decisions: digest identifier and per-type identifier, the 9:00 AM default times, digest text ("1 chore is overdue" / "3 chores are overdue", nil at zero), the digest gating, the per-type body, and `reminderFireDate` — the due date's day at the chosen hour, but only when that moment is still ahead (nil when the due date is not today or the time has passed). |
| `ReminderScheduler.swift` (new) | The `UNUserNotificationCenter` wrapper: the settings keys in `UserDefaults` (digest on/off, both times, per-type toggles), `requestAuthorizationIfNeeded` (the one prompt, on the first toggle-on), and `sync()` — cancel-all then rebuild: the daily repeating digest when on and something is overdue, one non-repeating calendar trigger per opted-in type due today. |
| `ChoreStore.swift` | `save()` resyncs the notifications after every successful save — the one-line hook that makes "rescheduled on Done / archive / edit" true without any screen's involvement. |
| `ManageChoresVC.swift` | The Reminders section (after the chore sections, before Backup): the digest toggle row (subtitle shows the time and the current overdue count when on), the two time rows (wheels pickers in alerts), and one toggle row per scheduled chore. Toggling on is the prompt; a denied status flips back and shows "Notifications Are Off". The section joins `isActionSection`, so its rows carry no delete control. |
| `ReminderDebugScreen.swift` (new, whole file inside `#if DEBUG`) | Lists the settings, the authorization status, and every pending notification (identifier, content, trigger) for simulator verification; launch argument `--debug-notifications`; routed in `SceneDelegate` after the backup round-trip check. |
| `NotificationPlanTests.swift` (new, 12 tests) | Digest pluralization and nil-at-zero, the gating combinations, the per-type body, the fire-date rules (today-at-a-future-hour fires; a passed hour, a non-today due date, and a missing due date do not; the day-boundary case), identifier stability and distinctness, and the default times' sanity. |
| `ChoreTrackerUITests.swift` | `testManageRemindersPersist`: no alert at launch, the digest and Vacuum's per-type toggles exist, the first toggle-on raises the system prompt and Allow sticks, and the toggle survives a relaunch. Named to run before the reset test alphabetically, so the seeded chores are still in the store. |
| `project.pbxproj` | The four new files hand-registered (classic project, no synchronized groups). |

**A test-harness finding:** the notification permission alert is a system alert — on this iOS
27.2 runtime it sits in SpringBoard's accessibility tree, not the app's (`app.alerts` sees
nothing; `springboard.alerts.buttons["Allow"]` sees it). The test reaches it through
SpringBoard. The suite's first run also failed `testQuickActionOpensAddScreen` with an empty
icon list — a cold-SpringBoard artifact of the simulator having just been booted; it passes on
every run since.

**Verification (accept per §3):**
- No prompt without user action — authorization is requested only from the toggle handlers;
  the test asserts zero alerts at launch, and the prompt appears only after the first
  toggle-on.
- The digest count matches the Overdue section — both read `ChoreStatusCalculator.status`;
  the pure part is unit-tested, and the reschedule rides `ChoreStore.save()`.
- The scheduling logic is unit-tested — 12 new tests; the logic suite is **61/61** green.
- Both scripts green: UI suite **13/13** (353.4 s, iPhone 18 Pro, fresh install); logic suite
  **61/61** (0.03 s class).
- Debug and Release builds succeed; the Release main binary carries zero
  `--debug-notifications` / `ReminderDebugScreen` strings while the Debug dylib carries them —
  the debug screen stays out of Release.
- Constraint-conflict grep **0** after a fresh launch (1410 CoreSimulator lines of liveness in
  the window).
- Not pixel-captured: the Reminders section sits below the fold of the page sheet, and the
  scratch screenshot harness proved flaky against it (swipes not landing on the sheet's
  table); the section's rows and switches are proven by the UI test instead (found, tappable,
  persistent), and the rows reuse the sheet's existing configuration machinery.
