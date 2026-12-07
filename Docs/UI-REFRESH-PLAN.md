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

Each phase leaves the app buildable, runnable, and green under `./Scripts/run-ui-tests.sh`.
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

### Phase 2 — Home screen redesign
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

### Phase 3 — Detail screens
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

---

## 4. Decisions needed before Phase 1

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
unwraps, `mostRecent` denormalization, `SummaryVC`, the section-blind `didSelectRowAt`.
