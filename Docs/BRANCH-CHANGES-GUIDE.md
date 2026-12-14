# `ec512b5` → `next-updates`: a guided tour of every change

Written for Seth, who wrote the original app in 2016 after the iOS 10 course. It assumes you're
comfortable with view controllers, `UITableView` data sources, segues, storyboards, and basic
Core Data — and explains everything else from scratch. If the 2016 code has grown fuzzy,
§2 re-describes how `master` worked before anything changes it.

> **TL;DR of the whole branch:** your 2016 app — storyboard screens, one global Core Data
> context, hardcoded colors, `fatalError` on errors, no tests — was rebuilt over 22 commits so it
> (1) launches on modern iOS again, (2) is readable in dark mode and at large text sizes,
> (3) does much more (scheduling, sections, one-tap Done, manage screen, summary stats, backups,
> undo, CSV export, reset, live search, local-notification reminders), (4) shows error alerts
> instead of crashing, and (5) is covered by 74 automated tests (13 UI + 61 logic).
> The app concept, the local-only Core Data storage, and the UIKit approach are unchanged.

**The numbers:** 22 commits · 59 files changed · ~9,400 lines added, ~1,300 removed ·
2 new test targets (UI tests, logic tests) and 2 shared schemes.

**Branch note:** `master` and `modernize-for-ios27` both sit at `bb71b10` — this guide's own
commit. Everything from the nav-title fix onward (Phases 6–9 and the fixes around them) lives on
`next-updates`, so the range for the eight newest commits is `bb71b10..next-updates`; the whole
branch is `ec512b5..next-updates` (`ec512b5` is the last pre-branch commit).

---

## 1. The map: what each commit did

Read the branch commit-by-commit; that's how the work was organized. `git log --oneline
ec512b5..next-updates` lists them oldest-last; here they are oldest-first:

| Commit | When | What it is |
| --- | --- | --- |
| `502387d` | Dec 5 | Re-saved `Main.storyboard` with current Interface Builder. **Cosmetic only** — Xcode rewrote the XML in the modern format (38+/45−). No behavior change; it just stops the file from churning on every future save. |
| `cb2b9a6` | Dec 5 | **The scene-life-cycle migration** — the change that makes the app launch on iOS 26+ at all. See §4. |
| `85eec4b` | Dec 5 | Added the `ChoreTrackerTests` UI-test target (XCUITest). See §4.4. |
| `1e4a9b6` | Dec 5 | Build settings for running on a physical iPhone: bundle id `com.SJS.ChoreTrackerTest`, your personal team `RD2AATF77D`. |
| `bb612e5` | Dec 5 | UI tests stopped hardcoding the bundle id (the script now reads it from the built app). |
| `b33f1d3` | Dec 6 | **Phase 0** — dark mode + broken layout fixes. See §5. |
| `a6f6cac` | Dec 7 | **Phase 1** — design tokens (`Theme`), the `ChoreStore` data layer, Dynamic Type rows, debug harness. See §6. |
| `220bf14` | Dec 7 | **Phase 1 follow-up** — "time ago" strings now step through minutes → hours → days → weeks. See §6.6. |
| `1fb90a3` | Dec 8 | **Phase 2** — due-date scheduling, status chips, sections, sort menu, one-tap Done, Manage Chores sheet. See §7. |
| `5eb85ea` | Dec 11 | **Phase 3** — detail screen rewrite, sheet-based editor, keyboard handling, delete-with-undo. See §8. |
| `e6db53f` | Dec 11 | **Phase 4** — Summary screen, per-chore stats & streaks, Core Data migration check. See §9. |
| `8d25d79` | Dec 11 | **Phase 5** — JSON backup/restore, logic-test target (39 tests), dead-code cleanup, accessibility pass. See §10. |
| `06cf72f` | Dec 11 | **Docs only** — extended `Docs/UI-REFRESH-PLAN.md` with Phases 6–10 (future work, not built). |
| `0a988b8` | Dec 11 | **Bug fix** — the editor's keyboard handling clipped the line you were typing; now it keeps the caret line visible. See §11. |
| `411a462` | Dec 12 | **Fix** — the home nav title truncated on 402 pt screens; the title goes left-aligned and the four actions group right. See §12.1. |
| `6715bd2` | Dec 12 | **Phase 6** — row and sheet text wraps instead of ellipsizing at accessibility sizes; the quick-action identifier gets a Debug audit. See §12.2. |
| `70172bd` | Dec 12 | **Fix** — the nav bar's metrics are pinned, so the title keeps its design size at every text size. See §12.3. |
| `b75245b` | Dec 12 | **Phase 7** — CSV companion export beside the JSON backup, and "Reset all data…" with a counted confirmation and no re-seed. See §13. |
| `b5c69ab` | Dec 12 | **Phase 8** — live search and filter on the home list, a no-match state, and a VoiceOver match count. See §14. |
| `3b05195` | Dec 12 | **Fix** — with an emptied store, the home "+" and the quick action guide to Manage Chores instead of opening a dead-end editor. See §15. |
| `d1aba0c` | Dec 12 | **Docs only** — profiles the UI suite's 5-minute runtime; the quick-action test is accepted as-is. See §15. |
| `a7f35c9` | Dec 13 | **Phase 9** — local notifications: a Reminders section in the Manage sheet, the daily overdue digest, per-chore due reminders. See §16. |

### How to explore the diff yourself

```bash
git log --oneline ec512b5..next-updates            # the 22 commits above
git diff ec512b5..next-updates --stat              # every file, with +/− counts
git show cb2b9a6                                   # one commit, full patch
git diff ec512b5..next-updates -- ChoreTracker/SceneDelegate.swift   # one file's diff
git log --oneline bb71b10..next-updates            # just the eight newest commits
```

On GitHub, the same view is
`https://github.com/seth-skocelas/ChoreTracker/compare/ec512b5...next-updates`
(note the **three dots** — GitHub's compare shows "everything on the branch since it forked from
master", which is exactly `ec512b5..next-updates` locally).

### The other document to read

`Docs/UI-REFRESH-PLAN.md` (added by commit `06cf72f`, though its Phases 0–5 sections were written
alongside the work) is the plan this branch executed: it lists every problem found in the 2016
code, the phases, the decisions made, and — unusually for a plan doc — a *verification log*
for each phase (what was built, what was measured, what's still open). Every section below maps
to a numbered section of that file. Phases 6–9 are now built (§§12–16 of this guide, §§12–18 of
the plan doc); only Phase 10 — the SwiftUI migration of the home list and editors — remains
scheduled.

---

## 2. The 2016 app: how `master` worked

> If it's been a while since you wrote this code, start here: the app as it shipped, screen by
> screen, before anything later in the guide changes it. Every section from §3 onward is a delta
> from this baseline. The formal weakness list is `Docs/UI-REFRESH-PLAN.md` §1; this is the
> story version.

### 2.1 Launch: the storyboard builds the app for you

- `@UIApplicationMain AppDelegate` plus `UIMainStoryboardFile = Main` in Info.plist: at launch,
  UIKit instantiates `Main.storyboard`'s initial view controller — a `UINavigationController`
  whose root is `MainVC` — and makes it the window's root. You never wrote window-creation code;
  a plist key did it. This is precisely the mechanism iOS 26+ no longer supports (§4).
- The delegate declared `var window: UIWindow?`, and the bottom of the file defined the two
  globals every screen used:

  ```swift
  let ad = UIApplication.shared.delegate as! AppDelegate
  let context = ad.persistentContainer.viewContext
  ```

  That `context` — the app's single shared Core Data write point — is the most important piece of
  plumbing in the 2016 codebase. Every screen reached for it directly; §6.2 replaces it.
- The same delegate lazily created the `NSPersistentContainer` ("ChoreTracker" model), called
  `fatalError` if the store failed to load, and saved via `saveContext()` (also `fatalError` on
  failure) from `applicationWillTerminate` — which iOS often never calls, so "save on quit" was
  best-effort. Real saves happened after editor actions.
- The Home-screen quick action ("Add Completed Chore", type
  `com.SJS.ChoreTracker.addChoreEvent`) arrived in `application(_:performActionFor:)`, which
  force-unwrapped `window!.rootViewController!` and fired the `aeChore` segue (§4.3 covers where
  it went).
- Other plist facts of the era: display name "MyChoreTracker", `armv7` in
  `UIRequiredDeviceCapabilities`, and seven bundled fonts (League Gothic ×4, Junction ×3) styling
  the UI.

### 2.2 The data model

Two entities and one relationship:

```
ChoreType                          ChoreEvent
  name: String?                      date: Date?        ← optional
  mostRecent: Date?                  notes: String?
  choreEvent: NSSet  ←────────────  choreType: ChoreType?   (Nullify deletion rule)
```

- `mostRecent` is a denormalized convenience copy of the type's newest event date — maintained
  *only* by the editor (§2.5), so anything touching events elsewhere could leave it stale. The
  store now re-derives it after every write (§6.2).
- `ChoreType`'s generated properties file lived at the repo root, referenced by a fragile `../`
  path — moved into the app folder in Phase 5 (§10.6).
- The SQLite store lives in the app's sandbox: local-only, no sync. The branch kept that
  constraint (§14) and added JSON export as the backup story instead (§10.1–10.2).

### 2.3 The home screen (`MainVC` + `ChoreCell`)

- **First launch:** `doChoreTypesExist()` fetches every `ChoreType`; if none, `createChoreTypes()`
  seeds nine hardcoded chores — Vacuum, Mop, Kitchen, Dishwasher, Bathroom, Laundry, Groceries,
  Misc., Dusting — with no schedules, because the concept didn't exist yet.
- **The list:** an `NSFetchedResultsController` over `ChoreType` on the global `context`. The
  segmented control (Most Recent / Chore Name) swaps the fetch's sort descriptors
  (`mostRecent` descending vs. `name` ascending); FRC delegate methods animate row
  inserts/deletes/moves. `viewDidAppear` reloads the whole table so edits show up on return.
- **Rows:** fixed 150pt (`heightForRowAt`), mostly empty. Each `ChoreCell` shows the chore name,
  the most recent event's elapsed time ("a moment ago"… or "No Entries"), and the event's notes in
  a `UITextView` with a hardcoded black 1pt border — the white-card-with-black-box that becomes
  invisible in dark mode (§5.1).
- **`getRecentChoreEvent(choreType:)`:** fetches events with predicate `choreType.name == %@`
  (matching by *name*, not the relationship) and no fetch limit — and when a type has no events,
  it **creates an empty `ChoreEvent` in the shared context and returns it**. It isn't saved
  immediately, but the next `saveContext()` persists it: the source of the app's legacy undated
  rows. Phase 0 makes it return nil instead (§5.2).
- **Navigation:** tapping a row performs the `SelectedChoreVC` segue with `objs[indexPath.row]`
  as the sender — ignoring the section index, so it picks the wrong object the moment sections
  ever exist. The "+" bar button performs the `ChoreDetailsVCNew` segue to add an event.

### 2.4 The history screen (`SelectedChoreVC` + `SelectedChoreCell`)

- Tapping a chore pushes its event history: another FRC, this time over `ChoreEvent`, with
  predicate `date != nil and choreType.name == %@` built from a force-unwrapped
  `(itemToEdit?.name)!`. Its segment reads Most Recent / Oldest (date sort direction), and the
  screen title becomes the chore's name.
- Same fixed 150pt rows. Each row repeats the chore name (redundant — the title already says it),
  shows the elapsed time, and carries the notes box.
- Row tap → the `ChoreDetailsVC` segue (edit that event); "+" → `ChoreDetailsVCNew` (add an event
  pre-scoped to this chore, wired in `prepare(for:)`).
- Note the `date != nil` predicate: this screen filtered undated events, but the fabrication bug
  (§2.3) still leaked them into the store for everything else to trip over.

### 2.5 The editor (`ChoreDetailsVC`) and the keyboard hack

- One screen for add and edit, pushed full-screen (nav title "Add/Edit Chore"): a `UIPickerView`
  of chore types, a `UIDatePicker`, a single-line notes `UITextView` (the delegate rejects
  newlines), a "Save Chore" button, and a trash bar button.
- Keyboard handling was `UIView.bindToKeyboard()` (`UIViewExt.swift`, credited in-file to the
  Devslopes course): it mutated `frame.origin.y` by the keyboard's delta on a constraint-managed
  view — and its own comment admitted it broke the simulator's keyboard. Phase 1 deleted it; the
  sheet-era editor that replaced this screen drives its scroll view from keyboard notification
  frames instead (§8.3).
- `savePressed`: create-or-update the event from picker/date/notes, `ad.saveContext()`, then
  `updateMostRecentChoreTypeDate(...)` — which re-fetched the type *by name*, force-unwrapped
  `chore.date!` and `mostRecent!`, and compared dates to keep the denormalized field current. The
  store owns that re-derivation now (§6.2).
- `deleteChore`: deleted immediately — no confirmation, no undo — then ran most-recent repair
  heuristics (`onDelete` / `isLastChoreType` flags) that could themselves fabricate an event via
  `getRecentChoreEvent`. Phase 3 replaced all of it with confirm + snapshot undo (§8.5).
- `loadItemData` did `datePicker.date = chore.date! as Date` — a crash waiting for any event with
  a nil date, and the fabrication bug manufactured those.

### 2.6 What it looked like — and what it cost

- **Chrome:** `barStyle="black"` nav bars, white `tintColor` overrides, League Gothic/Junction
  fonts, white cards with black borders — all hardcoded, none appearance-aware. With no
  `UIUserInterfaceStyle` in Info.plist, modern iOS hands the app a dark interface it cannot
  answer: white text on white cards (§5.1).
- **Effort:** logging a chore took four taps and three screens — home row → history → "+" →
  date/notes → Save. The branch's one-tap Done (§7.3) is the opposite shape.
- **Dead weight:** `SummaryVC.swift` and `ChoreTypeCell.swift` had zero references in
  `project.pbxproj` and no storyboard entries — code that looked live but could never run.
  `MainVC.generateTestData()` and the editor's `keyboardSize`/`activeTextView` variables were
  vestigial too. Phase 5 deleted the dead files (§10.6); Phase 4 revived `SummaryVC` as a real
  screen (§9.2).

### 2.7 The baseline in one paragraph

A storyboard-driven UIKit app: three pushed screens over a global Core Data context, one
`NSFetchedResultsController` per list, fixed-height rows with hardcoded colors, a denormalized
`mostRecent` kept current by one screen's best intentions, `fatalError` as the error strategy, no
tests, and no way to manage the chore list itself. Everything from §3 onward is the story of
replacing that baseline piece by piece — launch mechanism first (§4), then legibility (§5), then
the foundation the rest stands on (§6).

---

## 3. The mental shift (what's different about the codebase as a whole)

Your 2016 app followed the pattern every iOS 10 course taught: storyboards draw the screens, the
app delegate owns the window and the Core Data stack, every screen reaches for a **global
`context`**, and errors call `fatalError`. That pattern still *works* for small apps — the problem
is that iOS 26 stopped supporting half of it, and the other half (dark mode, large text, error
handling) was never addressed.

The branch keeps the same overall architecture (UIKit + storyboards + Core Data) but changes five
habits:

1. **One owner for data.** The global `let context = ...` is gone. A new `ChoreStore` class owns
   the Core Data stack, and every screen goes through it (`ChoreTracker/ChoreStore.swift`).
2. **Errors are shown, not fatal.** No `fatalError` remains. Failing fetches and saves throw, and
   screens display an alert (`presentStoreError` in `ChoreStore.swift:324-339`).
3. **Colors and fonts are semantic, not hardcoded.** `UIColor.label` / `.systemBackground` /
   asset-catalog colors that carry light *and* dark values, plus Dynamic Type everywhere.
4. **The interesting logic is "pure".** Due-date math (`ChoreStatus.swift`), stats math
   (`SummaryStats.swift`), time-ago strings (`Date+getElapsedInterval.swift`), and backup
   encoding (`ChoreBackup.swift`) are plain functions that take values and return values — no
   UIKit, no Core Data objects. That's what makes 61 unit tests possible in about a second.
5. **Screens are increasingly built in code.** Storyboards still host the main screens, but cell
   contents, the Manage sheet, the Summary screen, and the editor presentation are all Swift now.
   New screens (Manage, Summary) are 100% code — no storyboard at all.

---

## 4. Part 1 — Making the app launch on iOS 26+ (the scene migration)

**Commits:** `502387d`, `cb2b9a6`, `85eec4b`, `1e4a9b6`, `bb612e5`

### 4.1 The problem

On iOS 26+, an app built against the current SDK that still uses the old "app delegate life
cycle" — the `UIMainStoryboardFile` + `var window` pattern from 2016 — **installs and launches but
never shows any UI**. No crash, no window; just the launch screen forever. Apple's reason: modern
iOS (multi-window iPad, Live Activities, etc.) needs every app to declare its windows through the
**scene** system introduced in iOS 13.

> **Concept box — scenes vs. app delegate.** In the old world there was exactly one window and
> the `AppDelegate` owned it. In the scene world, the *app* manages sessions ("scenes"), and each
> scene — one window's worth of UI — gets its own delegate object (`UIWindowSceneDelegate`) that
> owns that window. On an iPhone with one app window the two models look similar, but the plumbing
> is different: the window must be created *by you*, in code, attached to a `UIWindowScene`.

### 4.2 What changed

| File | Change |
| --- | --- |
| `ChoreTracker/SceneDelegate.swift` | **New.** A `UIWindowSceneDelegate` that owns `var window`. In `scene(_:willConnectTo:options:)` (`SceneDelegate.swift:20-43`) it creates `UIWindow(windowScene:)`, sets the storyboard's initial view controller as root, and calls `makeKeyAndVisible()` — the three things the old storyboard startup did implicitly. |
| `ChoreTracker/Info.plist` | Added the `UIApplicationSceneManifest` dictionary: `UIApplicationSupportsMultipleScenes = false`, and a scene configuration naming `$(PRODUCT_MODULE_NAME).SceneDelegate`. This is how iOS knows to use the new class. (`UIMainStoryboardFile` stays — it's harmless and the storyboard is still the root's source.) |
| `ChoreTracker/AppDelegate.swift` | Gutted from 107 lines to 41. Gone: `var window`, the whole Core Data stack, `saveContext`, every lifecycle stub, and the bottom-of-file global `let ad = ...; let context = ...`. `@UIApplicationMain` became `@main` (the modern spelling). What remains is one method: `applyNavigationBarStyle()` (§5.3). |
| `ChoreTracker/Info.plist` | `UIRequiredDeviceCapabilities`: `armv7` → `arm64` (32-bit devices haven't existed since iPhone 5s; the old value just confuses modern tooling). |

### 4.3 The two lifecycle details that bit

- **Saving moved.** The old app saved Core Data in `applicationWillTerminate` — which scenes
  **never call**. The save now happens in `sceneDidEnterBackground`
  (`SceneDelegate.swift:69-72`), via `ChoreStore.shared.saveSilently()`.
  This is the standard rule: backgrounding is your last chance to save.
- **Quick actions moved.** The Home-screen long-press shortcut ("Add Completed Chore") used to
  arrive in `application(_:performActionFor:)`. Now it arrives two ways: at launch, in
  `connectionOptions.shortcutItem` inside `willConnectTo`; while the app is running, in
  `windowScene(_:performActionFor:completionHandler:)`. Both funnel into one `handle(_:)` method
  (`SceneDelegate.swift:98-118`). Its type string lives in one constant, `QuickAction.addChoreEventType`,
  matching the `Info.plist` entry. Note the `DispatchQueue.main.async` in there: the presenting
  screen's view isn't in the window hierarchy until `makeKeyAndVisible()` finishes its run-loop
  pass, so presenting immediately after would fail.

### 4.4 Test infrastructure that came with it

- `ChoreTrackerTests/ChoreTrackerUITests.swift` — a **UI test target** (`productType
  com.apple.product-type.bundle.ui-testing`). XCUITest drives the real app on a simulator like a
  user would: tap buttons, type text, assert what's on screen. It grew to **13 tests** across the
  branch — the file map in §18 lists them.
- `Scripts/run-ui-tests.sh` — runs them headlessly. Two non-obvious things it does, both learned
  the hard way: it installs the built `.app` with `simctl install` *before* running tests (the
  test runner alone doesn't put an icon on the Home Screen, which the quick-action test needs),
  and it exports `CHORE_APP_BUNDLE_ID` read from the built app's Info.plist so the tests never
  hardcode the identifier (commit `bb612e5`).
- `1e4a9b6` changed the app target's build settings to `com.SJS.ChoreTrackerTest` + team
  `RD2AATF77D` so the app installs on your personal iPhone alongside the App Store version.
  ⚠️ Watch item: the quick-action type string still says `com.SJS.ChoreTracker.addChoreEvent` —
  it works only because the plist and the Swift constant match each other. The plan schedules an
  audit of this coupling in Phase 6.

---

## 5. Part 2 — Phase 0: making the screen usable again (dark mode + layout)

**Commit:** `b33f1d3` · Plan doc §5

### 5.1 Why the screen was unusable

Verified by running the 2016 build on a current simulator and toggling dark mode:

- **Light mode:** fine. **Dark mode:** black table background, white card shells, and *invisible
  text* — white text on white cards.
- Root cause 1: the storyboard hardcoded light colors (`red="1" green="1" blue="1"...`) for
  backgrounds, while cell labels were left with **no** `textColor` at all. A nil text color means
  "use the adaptive label color" — white in dark mode — which lands on the hardcoded white card.
- Root cause 2: the cell's constraints were internally contradictory. The notes `UITextView`
  carried a fixed `width=311`/`height=83` *and* edge pins, so Auto Layout satisfied the cell by
  **breaking** constraints — which ones got dropped varied by device width. Interface Builder
  had even flagged it: `misplaced="YES"` in the XML.
- Root cause 3: fixed 150pt rows, mostly empty. Root cause 4: `barStyle="black"` nav bars and
  white `tintColor` overrides — deprecated iOS-12 chrome that paints a dark bar with an invisible
  title in light mode.

### 5.2 What changed

> **Concept box — semantic colors & trait collections.** iOS doesn't hand your app one color
> scheme; it hands you *traits* (light vs. dark, text size, contrast) and expects your UI to
> adapt. "Semantic" colors like `.label`, `.secondaryLabel`, `.systemBackground`,
> `.secondarySystemBackground`, `.separator` are names that resolve to the right value for the
> current trait collection — black text in light mode, white in dark, automatically. The fix for
> dark mode is never "pick better hardcoded colors"; it's "use names that mean *text* and *surface*
> and let the system resolve them."

- **`Main.storyboard`:** every hardcoded color deleted; backgrounds became
  `systemColor="systemBackgroundColor"` (plus a `<capability name="Color styles">` declaration the
  storyboard format requires). Both cell prototypes became **empty shells** — `customClass` +
  `reuseIdentifier` only, no subviews, no constraints, no `misplaced` flags. The `barStyle="black"`
  and white tints went away.
- **`ChoreCell.swift` / `SelectedChoreCell.swift`:** row contents are now built in code in
  `awakeFromNib` — the name label, the relative-time label on the same baseline, an optional
  one-line note that collapses the row when empty. All semantic colors; all
  `adjustsFontForContentSizeCategory = true` (Dynamic Type opt-in, §6.4).
- **`MainVC` / `SelectedChoreVC`:** `rowHeight = UITableView.automaticDimension` +
  `estimatedRowHeight` replaced the fixed 150pt, so rows size to their content.
- **`ChoreDetailsVC`:** the notes box got `.secondarySystemBackground` + a `UIColor.separator`
  border — with a twist worth knowing: `CALayer.borderColor` is a static `CGColor` *snapshot*, so
  it must be re-resolved when the appearance flips (done in `traitCollectionDidChange` at the
  time; later modernized to `registerForTraitChanges`, §8.4).
- **`getRecentChoreEvent` fix:** on master, asking for a never-logged chore's recent event
  *fabricated* a `ChoreEvent`, inserted it into the shared context, and never saved it — polluting
  the context so the next `saveContext()` persisted empty events with `date == nil` (the source of
  the legacy undated rows the app still tolerates). It now returns `ChoreEvent?` — nil, nothing
  inserted (`ChoreStore.swift:54-66` is the successor).
- **`LaunchScreen.storyboard`:** white background → `systemBackgroundColor` (one line).

### 5.3 The nav bar appearance (still in `AppDelegate.swift` today)

`applyNavigationBarStyle()` builds one `UINavigationBarAppearance` with
`configureWithDefaultBackground()` and assigns it to all three of `standardAppearance`,
`compactAppearance`, `scrollEdgeAppearance` (the three bar modes a nav bar can be in). The League
Gothic title survives here — as `titleTextAttributes` on that appearance, scaled through
`UIFontMetrics` so it grows with Dynamic Type. Decision 3 in the plan: custom face for the title
only, system font for everything else.

---

## 6. Part 3 — Phase 1: the foundation (tokens, data layer, Dynamic Type)

**Commits:** `a6f6cac`, `220bf14` · Plan doc §6

### 6.1 `Theme.swift` — design tokens

> **Concept box — design tokens.** Instead of every screen inventing its own spacing, corner
> radii, and colors, the app defines named values once ("design tokens") and everyone uses them.
> It sounds bureaucratic; it's what makes a UI change a one-line change later.

`ChoreTracker/Theme.swift` is 76 lines holding two enums:

- `Theme.Spacing` (`xs`=4, `sm`=8, `md`=16, `lg`=24), `Theme.CornerRadius`, and the color tokens
  `accent`, `overdue`, `dueToday`, `done`, `doneSolid` — each resolved from an **asset-catalog
  color set** with a system fallback (`UIColor(named:) ?? .systemBlue`).
- `Typography` — the Dynamic Type text styles (`.headline`, `.subheadline`, …), the scaled nav
  title, and a `label(_:color:alignment:)` factory that wires up
  `adjustsFontForContentSizeCategory` so no screen forgets it.

The five new color sets in `Assets.xcassets` (`Accent`, `Overdue`, `DueToday`, `Done`, `DoneSolid`)
each carry an **explicit light value and dark value** — the asset catalog is where "semantic
color" gets its app-specific flavors. (Phase 5 darkened the light-mode values later for contrast —
§10.5.)

### 6.2 `ChoreStore.swift` — the data layer

The biggest structural change in the branch. Before: `AppDelegate` owned an
`NSPersistentContainer`, a global `let context` at the bottom of the file let every screen touch
it, and both load and save errors called `fatalError` (crash the app). After: one `final class
ChoreStore` (`ChoreTracker/ChoreStore.swift`) that everything goes through:

- **Load with migration** (`:30-46`): store descriptions ask Core Data to
  `shouldMigrateStoreAutomatically` / `shouldInferMappingModelAutomatically` — so a store written
  by an older model version upgrades instead of failing to open. A load error is *stored*
  (`loadError`) and shown to the user, not fatal. `isAvailable` lets screens check first.
- **Throwing API**: `fetch<T>(_:) throws`, `save() throws`, plus `saveSilently()` for call sites
  with nowhere to show an error. Screens wrap calls in `do/catch` and call `presentStoreError`.
- **Ownership of derived data**: `mostRecent` (a chore type's "last done" date) is a
  denormalized convenience field — on master only the editor maintained it, so it went stale
  whenever events changed elsewhere. Now the store re-derives it after *every* write
  (`refreshMostRecent`, `:177-181`), so no screen can forget.
- **The whole chore catalog lives here too**: `activeChoreTypes()`, `createChoreType`,
  `renameChoreType`, `setSchedule`, `archiveChoreType`, `deleteChoreType` (deletes the type's
  events explicitly, because the relationship nullifies rather than cascades), `reorderChoreTypes`,
  first-launch seeding (`defaultChoreSeeds` — the nine classic chores, now *with* sensible
  intervals), and a one-time `assignSortIndicesIfNeeded()` backfill that gives an upgraded store a
  manual order (alphabetical, the order the list always showed) guarded by a UserDefaults flag.
- **Undo support**: `deleteWithSnapshot` / `restore(snapshot:)` — see §8.5.

`AppDelegate`'s Core Data stack and the global `context` are gone completely — the final
41-line file's only job is the nav-bar appearance (§5.3). (The plan doc mentions transitional
`sharedModel`/`saveContext` shims on the app delegate; in the committed history they never
survived past the migration commits.)

### 6.3 Force unwraps removed

The plan's audit list (`UI-REFRESH-PLAN.md` §1) found `ChoreType.name!`, `mostRecent!`, `date!`,
`persistentStores.first!.url`, and friends — each a crash waiting for an empty store or a legacy
nil date. All became `?? "Untitled chore"`, `if let`, or store URLs. The one deliberate
`fatalError` left is the standard `init(coder:)` stub in code-built screens ("this screen is never
loaded from a storyboard") — that's the Apple-recommended pattern, not legacy risk.

### 6.4 Dynamic Type, properly

Two mechanisms now work together:

1. Every font comes from `UIFont.preferredFont(forTextStyle:)` (a **text style**, not a point
   size), and every label sets `adjustsFontForContentSizeCategory = true` — so when the user
   raises their text size in Settings, labels grow.
2. Layouts that can't just grow — a row with two labels sharing one line — restructure instead.
   `ChoreCell` gives the chore name `.defaultHigh` compression resistance and the elapsed time
   `.defaultLow` (the time truncates first, the name never does), and from accessibility sizes on
   the row **stacks vertically** (name over time). It re-layouts on text-size changes via
   `registerForTraitChanges([UITraitPreferredContentSizeCategory.self])` — the modern replacement
   for the deprecated `traitCollectionDidChange`.

### 6.5 The debug harness

`DebugVerificationVC.swift` (whole file inside `#if DEBUG`, so it's **compiled out of Release
builds** — verified by string-scanning the Release binary) plus `DebugLaunchOptions` in the same
file let a verification run reach any state without tapping: launch arguments
`--debug-verification`, `--debug-appearance=light|dark`, `--debug-content-size=large|ax-large|ax-xxxl`
are read in `SceneDelegate.initialRootViewController()` and applied to the window **after**
`makeKeyAndVisible()` (a fresh window silently drops trait overrides set before that — a real
gotcha discovered during the work). The UI tests use the same arguments (§9.4, §10.3, §10.6).

### 6.6 The "time ago" rewrite (`Date+getElapsedInterval.swift`)

The 2016 version had two bugs, both fixed:

- Its future-date guard (`self.timeIntervalSinceNow > Date().timeIntervalSinceNow + 1000`) was
  effectively dead — the baseline is ~0 seconds, so the check compared against a nonsense offset.
- It computed only year/month/day components, so **anything under a day read "a moment ago"**: a
  chore logged a minute ago and one logged that morning were identical, and 1420 minutes reported
  as "a moment ago" instead of "23 hours ago".

The new version steps through raw elapsed seconds — <1 min → "a moment ago", minutes, hours, days,
weeks (up to 52) — and only uses calendar components for months/years, because those aren't fixed
numbers of days. It also takes an injectable `now:` parameter, which is what makes it unit-testable
(§17, pattern 2). Pluralization lives in one `phrase(_: )` helper.

### 6.7 Model version 2 and deployment target

- `ChoreTracker.xcdatamodeld` gained a second model version, `ChoreTracker2` (created here with
  *no* new fields — a deliberate rehearsal so the migration path was exercised before real
  columns arrived in Phase 2). `.xccurrentversion` now points at it; the app bundle carries both
  `.mom` files plus the mapping model, and `ChoreStore`'s migration flags do the upgrade.
- `IPHONEOS_DEPLOYMENT_TARGET`: **15.0 → 17.0** (decision 4). This unlocked the sheet detents API
  (`UIMenu`, `registerForTraitChanges`, `@Observable` for the future) — at the cost of dropping
  iOS 15/16 devices.

---

## 7. Part 4 — Phase 2: the home screen becomes a tracker

**Commit:** `1fb90a3` · Plan doc §3 (Phase 2)

This is the phase that changes what the app *is*: from a diary ("what did I do?") to a tracker
("what's due?"). Logging a chore went from four taps and three screens to **one tap**.

### 7.1 New model fields (in `ChoreTracker2`)

`ChoreType` gained four attributes (see `ChoreTracker/ChoreType+CoreDataProperties.swift`):

| Field | Type | Meaning |
| --- | --- | --- |
| `intervalDays` | Int32, default 0 | "Every N days" schedule. 0 = no schedule (log-only). |
| `dueDate` | Date? | An explicit next-due date that overrides the interval. |
| `archivedAt` | Date? | nil = active; set = archived (off the home list, history kept). |
| `sortIndex` | Int32, default 0 | Position in the user's manual order (Manage sheet). |

Because these are optional-or-defaulted additions, Core Data's **lightweight migration** handles
the upgrade with no mapping-model work — and Phase 4 *proved* it against a real v1 store (§9.4).

### 7.2 `ChoreStatus.swift` — the scheduling brain (new, 151 lines)

> **Concept box — enums with associated values & pure functions.** `ChoreDueStatus` is an enum
> whose cases carry data: `.overdue(days: 3)`, `.dueToday`, `.upcoming(days: 2)`,
> `.neverLogged`, `.noSchedule`. Swift forces you to handle every case in a `switch`, so the
> compiler itself guarantees no screen forgets "overdue" exists. And the calculator is a
> collection of **pure functions** — inputs in, output out, no Core Data objects required (the
> Core Data overloads just unwrap into the pure ones), no shared state. Pure code is testable in
> milliseconds and can't be in a weird half-state.

`ChoreStatusCalculator` (`ChoreStatus.swift:84-150`) answers two questions:

- `nextDueDate(...)`: explicit `dueDate` wins; otherwise `mostRecent + intervalDays`; nil when
  there's nothing to compute from.
- `status(...)`: turns that date into a `ChoreDueStatus` using **whole calendar days**
  (`startOfDay` on both sides) — so "due today" doesn't flip at midnight-to-midnight boundaries
  mid-conversation. Days > 0 → overdue, == 0 → due today, < 0 → upcoming.

The same enum also carries the **chip text** ("Overdue 3d") and the **VoiceOver phrase**
("overdue by 3 days") — one source of truth for what the row shows *and* says.

### 7.3 `MainVC.swift` — rewritten home screen

The 2016 version rode an `NSFetchedResultsController` (FRC) — the course-era way to get
incremental sections. It's gone, deliberately:

> **Why drop the FRC?** An FRC shines when the *fetch itself* defines the sections (one per sort
> key) and the list is big. Here the sections are **derived state** — each chore's due status,
> recomputed on every reload — and a household's chore list is a dozen rows. `reloadSections()`
> (`MainVC.swift:138-155`) now does a plain fetch, groups with a dictionary, drops empty sections,
> and sorts. The grouping logic is readable in one place instead of spread across FRC delegate
> callbacks. This is a judgment call, not a rule — for a 10,000-row list you'd want the FRC back.

What the screen gained:

- **Sections** Overdue / Due Today / Upcoming / Never Logged / No Schedule (`ChoreSection` enum,
  display order defined there).
- **Sort menu**: the old two-segment `UISegmentedControl` (Most Recent / Chore Name) became a
  nav-bar `UIMenu` button (`sortItem`, `MainVC.swift:53-55, 288-300`) with four modes — Most
  Recent, Name, Due Date, Least Often — checkmark on the current choice, persisted in UserDefaults
  so it survives relaunch. `UIMenu` is the modern replacement for action-sheet-as-menu.
- **One-tap Done**: every row has a 44pt checkmark button (`ChoreCell`), plus a swipe-left
  **Done** action (`MainVC.swift:244-254`) — both call `markDone`, which logs today's event and
  reloads so the row jumps to its new section. The Done button fires a light haptic
  (`UIImpactFeedbackGenerator`).
- **Long-press** on a row opens the editor scoped to that chore (with a `suppressSelection` flag
  so the tap that follows the long press doesn't also navigate).
- **Manage** bar button (left) and **Summary** chart button (right, added Phase 4) join the "+".
- **Empty state** (`MainVC.swift:325-366`): a centered SF Symbol + "No chores yet" + "Add Chores"
  button, shown when the store holds no active types. Built as a plain `UIStackView` in code.
- Bug fix from the audit: `didSelectRowAt` used `objs[indexPath.row]`, ignoring the section —
  wrong object once sections existed. Now it indexes `sections[section].chores[row]`.

### 7.4 `ChoreCell.swift` — the row, redesigned

The row is now: **name** (headline, `.label` color) on top; a **meta line** below carrying the
status **chip** (capsule of the status color at 15% alpha with colored text — red/orange/accent)
and the elapsed time (`.secondaryLabel`); an optional one-line **note preview** that collapses the
row when empty; and the 44pt **Done button** trailing. Two low-priority bottom constraints
(`noteBottom` / `metaBottom`, `ChoreCell.swift:118-121`) decide which line owns the row's bottom —
exactly one is active depending on whether a note shows, so the row height always comes from
content. The chip's corner radius tracks its height in `layoutSubviews` so it stays a capsule at
every text size. VoiceOver hears the full phrase ("Vacuum, overdue by 3 days, double tap to mark
done"), not the chip's abbreviation.

### 7.5 `ManageChoresVC.swift` — new screen (453 lines)

The audit found `createChoreTypes()` hardcoded nine chores with no way to add/rename/delete one.
This screen makes the chore list **user data**:

- A `UITableViewController` built 100% in code (no storyboard), presented as a **page sheet**
  with medium/large detents from the home screen's Manage button.
- Sections: active chores, archived chores (when any), and — added in Phase 5 — **Backup**.
- Tap a chore row → action sheet: Rename…, Set Schedule… (number pad alert with validation and a
  "Clear Schedule" destructive option), Archive/Unarchive, Delete… (confirmation naming the
  consequence: "The chore and its entire log history are deleted permanently").
- **Edit** mode: native table reordering (`moveRowAt` → `store.reorderChoreTypes`) and swipe/
  button delete.
- Rows use `UIListContentConfiguration` (the modern cell-content API) and carry
  `accessibilityIdentifier`s so UI tests can find rows without depending on copy text.
- A `mutate(_:)` helper runs one edit, reports failures via `presentStoreError`, and notifies the
  presenter through `onChanges` — the same callback pattern every sheet in the branch uses.

---

## 8. Part 5 — Phase 3: detail screens and the sheet-based editor

**Commit:** `5eb85ea` · Plan doc §7

### 8.1 `SelectedChoreVC.swift` — the chore's history, rewritten

Was: a 150pt-row list of identical empty boxes. Now (`SelectedChoreVC.swift`):

- A **summary header** (table header view): "Last done 3 days ago" + "12 entries · every 7 days",
  re-measured with `systemLayoutSizeFitting` on width changes and on text-size changes
  (`registerForTraitChanges`).
- Events **grouped by month** — "December 2026 · 10 entries" — built by `groupByMonth` keeping
  first-seen order so the Most Recent/Oldest segment controls direction. Legacy events with no
  date (the Phase-0 bug's leftovers) land in their own "No Date" section instead of crashing the
  grouping.
- Same FRC-drop rationale as the home list: month sections are derived state over a small list.
- Rows open the editor as a sheet; deletes there offer **undo** on this screen (§8.5).

### 8.2 `ChoreDetailsVC.swift` — the editor becomes a sheet

> **Concept box — sheets vs. push segues.** A push segue replaces the screen (with a back button).
> A **page sheet** slides up over it, with draggable **detents** (height stops: `.medium()`,
> `.large()`) and a grabber. Sheets are the modern idiom for quick data entry — the context stays
> visible underneath. The trade-off: a sheet doesn't re-trigger the presenter's appearance
> callbacks when it dismisses, so screens must wire explicit refresh callbacks.

Every entry point — home "+", home long-press, history "+", history row taps, the quick action —
now presents the same editor via one extension method, `presentChoreEditor(event:choreType:
onChanges:onEventDeleted:onDismiss:)` (`ChoreDetailsVC.swift:403-439`), which instantiates the
storyboard scene `aeChore`, wraps it in its own `UINavigationController` (a sheet has no back
button, so the bar gets an explicit **Done** on the left; the trash button hides when adding), and
opens at the **large** detent (at medium, the date picker and Save sit below the fold).

The editor's form is **notes-first**: logging is one tap from home, so the editor's real job is
"add a note or fix the date" — the notes box sits at the top where the eye lands. The chore picker
is scoped to a single type when adding from a detail screen.

### 8.3 Keyboard handling (the hard-won part)

Three generations of keyboard handling exist in this branch's history, and the final one is in
`ChoreDetailsVC.configureScrolling()` / `adjustBottomForKeyboard()` / `scrollTypingLineIntoView()`:

1. **2016:** `UIView.bindToKeyboard()` mutated `frame.origin.y` on a constraint-managed view —
   fighting Auto Layout, broken by the simulator keyboard. Deleted (`UIViewExt.swift` removed).
2. **Phase 1:** switched to `UIKeyboardLayoutGuide`.
3. **Phase 3 (final):** the layout guide *doesn't track inside a sheet presentation*, so the
   scroll view's bottom is a plain constraint (`scrollViewBottom`) driven from the keyboard
   notification frames: on `keyboardDidShow`/`keyboardDidHide`, convert the frame into the view's
   coordinates, compute the lift, animate the constraint's constant with the keyboard's own
   duration. Guards: skip notifications while `isBeingDismissed` (dismissal transitions deliver
   garbage frames), and skip until `view.window != nil`.

The scroll view's content-guide constraints are built **in code, not the storyboard** — Interface
Builder can't express a constraint whose second item is a scroll view's content guide, and a
hand-written one crashes at nib decode. A "fill" constraint (`contentStack.height >=
frameGuide.height`, minus `2 * padding` — the padding subtraction is another discovered gotcha,
else the content rests 32pt taller than the frame and Save sits below the fold) lets the notes box
absorb spare height.

### 8.4 Modern trait observation

`traitCollectionDidChange` is deprecated on an iOS 17 target. The notes-border refresh and the
header re-layout now use `registerForTraitChanges([UITraitUserInterfaceStyle.self])` /
`([UITraitPreferredContentSizeCategory.self])` with typed closures. Small API, but it's the
current idiom.

### 8.5 Delete with undo — value snapshots

> **Concept box — why a snapshot, not the object.** After `viewContext.delete(event)`, the
> `ChoreEvent` object is dead — keeping a reference to it and "undeleting" is not a Core Data
> operation. So undo carries a **value snapshot** instead: `ChoreStore.EventSnapshot` is a plain
> struct of (chore type, date, notes). `deleteWithSnapshot` returns one (nil for a type-less
> legacy event, which then simply deletes with no undo offered — no force unwrap anywhere);
> `restore(snapshot:)` re-creates the event and re-derives `mostRecent`.

The UI: `UndoBanner.swift` (new, 152 lines) — a transient card that slides over the bottom,
says what happened, offers **Undo**, auto-hides after 6 seconds, and replaces any existing banner.
Any screen shows one via `UIViewController.showUndoBanner(message:onUndo:)`. The editor hands the
snapshot to its presenter through `onEventDeleted` *after* the sheet dismisses, so the banner
appears where the user lands.

---

## 9. Part 6 — Phase 4: the Summary screen

**Commit:** `e6db53f` · Plan doc §8

### 9.1 `SummaryStats.swift` — the math (new, 186 lines, pure)

Same pattern as `ChoreStatusCalculator`: all the insight logic, zero Core Data/UIKit. Inputs are
plain arrays of events and types plus a `now:`; output is a `PeriodSummary` (total completions,
distinct days, chore count, and one `ChoreSummaryRow` per chore: count, **share** of the window's
work, streaks, last done).

The interesting rule is **streaks** (`SummaryStats.swift:154-177`): a streak is a run of
consecutive completions where each gap stays within the chore's interval; the first
over-interval gap starts a new run. `best` is the longest run in history; `current` is the
trailing run — but only while the chore is still on time (once the last completion is older than
the interval, the streak is broken and reads 0). Unscheduled chores (interval 0) get `nil` — no
on-time concept. Sorting and tie-breaks are deterministic (count desc, then name) so the list
never jitters between reloads.

### 9.2 `SummaryVC.swift` — rewritten, built in code

The 2016 `SummaryVC.swift` was **dead code** — never in the app target's Sources phase, never in
any storyboard, no entry point. Phase 4 rewrote it outright as a code-built screen pushed from the
home screen's new chart button: a Week/Month segmented control (persisted in UserDefaults), an
overview card ("N chores done this week · across D days · C chores"), a chart card, and one row
per chore via `SummaryChoreCell` (name + count on one line; "share · streak · last done" beneath;
stacks at accessibility sizes — and note its setup lives in the designated initializer, because a
programmatically registered cell never gets `awakeFromNib`).

Two layout lessons recorded in the code comments:

- The **table header is frame-driven** (`translatesAutoresizingMaskIntoConstraints` left *true* +
  `.flexibleWidth` + re-measure in `viewWillLayoutSubviews`): with translation disabled, the
  header collapsed to its content's intrinsic width (275pt inside a 402pt table).
- The **chart is UIKit-drawn, not Swift Charts** — a documented deviation. Six configurations
  were captured on the iOS 27.2 simulator: horizontal `BarMark` renders each category label
  *above* its bar row (cramped at 9+ chores) regardless of configuration; vertical columns
  rotate/truncate long names; `RectangleMark` is position-based, not extent-based, so it can't
  draw "count as bar length". The UIKit fallback — a track view per chore with a fill constrained
  `width = track.width × count/max` — gives the classic name-left/bar-right layout on every
  supported iOS version, with Dynamic Type and dark mode fully under the app's control.

### 9.3 UI tests added

`testSummaryScreen` (waits for the overview, **taps Week explicitly** — the persisted period made
the test order-dependent on whatever ran before it, a classic test-isolation lesson) and
`testStoreMigrationCheck`.

### 9.4 `MigrationCheck.swift` — proving the upgrade path (new, DEBUG-only)

The acceptance criterion was "seed data → upgrade → data intact, asserted in a test". Since a
real user can only ever experience **v1 → current** (the shipped App Store build wrote v1), the
check seeds a *temporary* `.sqlite` store with the original `ChoreTracker` model (still bundled),
closes it, reopens it with the current model, and asserts 10 facts: names/mostRecent survived;
`intervalDays`/`sortIndex` defaulted to 0; `archivedAt`/`dueDate` nil; event dates/notes/type
links intact. A report screen lists each result; the UI test launches the app with
`--debug-migration-check` and waits for the report. It never touches the real store.

---

## 10. Part 7 — Phase 5: backup, tests, cleanup, accessibility

**Commit:** `8d25d79` · Plan doc §9

### 10.1 `ChoreBackup.swift` — the backup format (new, 243 lines)

Local-only data means no iCloud recovery, so **export is the backup story**. The format is
schema-versioned JSON with three decisions worth understanding:

- **Dates ride as JSON numbers** (seconds since Apple's reference date), not ISO strings:
  `JSONEncoder`/`JSONDecoder`'s default `.deferredToDate` strategy round-trips a `Double` exactly,
  so an event logged at 14:03:27.481 comes back at the same instant — an ISO string would
  truncate the sub-second part.
- **The event→type link is a `typeIndex`** into the file's own `choreTypes` array, resolved by
  *object identity* at encode time. Two chore types may share a name (indices can't), and legacy
  type-less events import back type-less rather than being silently dropped.
- **Deterministic output**: types sorted by manual index then name, events by date (undated last,
  then notes), pretty-printed with sorted keys — so two exports of the same store are
  byte-identical. Easy to diff, easy to test.

`Codable` (Swift's automatic encode/decode synthesis — you declare the struct, the compiler writes
the JSON machinery) does the heavy lifting; the DTOs are `Equatable` so tests can compare whole
files.

**Import is atomic** (`importBackupData`, `ChoreBackup.swift:193-242`): decode *and* validate the
entire file (schema version ≤ current, every `typeIndex` in range) **before** anything is
presented or deleted; then wipe-and-recreate runs as one save with `viewContext.rollback()` on any
failure — a damaged or foreign file is refused with a reason, and the store can never end up
half-wiped. `mostRecent` is re-derived from the imported events afterwards, because the store —
not the file — owns that value (a hand-edited file can't make it lie).

### 10.2 The export/import UX (`ManageChoresVC`)

A **Backup** section in the Manage sheet: "Export Backup…" writes
`ChoreTracker-Backup-<date>.json` to a temp directory and hands the URL to
`UIActivityViewController` (the share sheet → Files app, AirDrop, Mail). "Import Backup…" opens
`UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)` — `asCopy` moves
the picked file into the app's own temp directory, so no security-scoped access is needed.
Because the picker dismisses itself with an animation *after* handing over the URL, presenting over
that animation is rejected — the screen waits it out (`presentWhenReady`, a bounded poll) before
showing the confirmation. Replacement is destructive, so the alert **names both sides' counts**
first: "Importing replaces your 8 chores and 42 entries with the backup's 9 chores and 51
entries. This can't be undone."

### 10.3 `BackupRoundtripCheck.swift` — the proof (new, DEBUG-only)

Same harness pattern as `MigrationCheck`: launch with `--debug-backup-roundtrip` → export the live
store → wipe it → import the file back **through the same code path the Import button uses** →
report PASS/FAIL on screen (every chore, event, date, note survived). Because import is atomic, a
failing check cannot damage the store it runs against.

### 10.4 The logic-test target — 39 unit tests

`ChoreTrackerLogicTests/` is a new **unit-test target** (hosts in the app via `TEST_HOST`, so the
whole suite runs in ~30ms) testing only the pure functions — the payoff of the "pure logic"
architecture:

| File | Tests | Covers |
| --- | --- | --- |
| `ChoreStatusCalculatorTests.swift` | 11 | Interval vs explicit due date, section titles, VoiceOver phrases, whole-day boundaries |
| `ElapsedIntervalTests.swift` | 6 | Pluralization, the 52-week ceiling, calendar months/years, future dates |
| `SummaryStatsTests.swift` | 12 | Streaks (broken/growing/whole-day rules), week/month window boundaries, period copy |
| `ChoreBackupTests.swift` | 10 | Sub-second round trip, nil-field survival, deterministic ordering, foreign/newer-schema refusal |

The Core Data object graph is deliberately *not* rebuilt on stand-in data here — it's covered
end-to-end by the UI tests and debug screens instead. `Scripts/run-logic-tests.sh` runs the suite.

### 10.5 Accessibility pass

- The four light-mode chip colors were **darkened** so chip text on the 15% tint clears the 4.5:1
  contrast ratio (measured 3.39–4.34 before, 4.84–4.90 after). This is why `Theme`'s asset values
  changed rather than the code.
- The swipe-to-done action got its own **`DoneSolid`** token: white text on the chip green measured
  1.70:1 in dark mode — a solid surface carrying a white foreground needs its own darker pair
  (5.16:1 now).
- The editor's notes `UITextView` got `accessibilityLabel = "Notes"` (a text box announces itself
  as nothing without one).
- Home-row VoiceOver order was audited and deliberately left as-is (it matches the visual layout;
  swipe actions are exposed automatically).

### 10.6 Cleanup

- `ChoreTypeCell.swift` **deleted** (dead since 2016 — never in the Sources phase).
- `ChoreType+CoreDataProperties.swift` **moved** from the repo root (a fragile `../` file
  reference) into `ChoreTracker/`.
- **Six of seven font files deleted** (Junction ×3, League Gothic CondensedItalic/CondensedRegular/
  Italic); only `LeagueGothic-Regular.ttf` survives — the nav-title face — and `UIAppFonts` in
  Info.plist was trimmed to match.
- `.gitignore`: `build-release/` added.
- Four more UI tests: `testBackupRoundtripCheck`, `testDarkModeLaunch` (the `--debug-appearance=dark`
  argument through the whole core flow), `testManageChoresAddAndDelete` (self-healing: clears
  leftovers from failed runs first), `testEditorDoneDismissesSheet`.

---

## 11. Part 8 — the keyboard fix and the plan extension

### `0a988b8` — the keyboard-clipping fix

**Report:** in the editor, dark mode, keyboard open — the line being typed got clipped; the notes
box's top edge and "Notes:" label were pushed out from under the sheet's bar.

**Root cause:** the editor re-scrolled the **Save button** into view on every keyboard event and
layout pass. The form is taller than the keyboard-adjusted viewport, so scrolling Save up pushed
the top of the notes box — the line the user is reading — out of sight. The keyboard lift itself
worked; the re-scroll *target* was wrong.

**Fix:** `scrollSaveIntoView` became `scrollTypingLineIntoView` (`ChoreDetailsVC.swift:191-197`) —
while the notes box is first responder, scroll the **caret line**
(`notes.caretRect(for: range.end)`, inset by a small margin) into view instead. Notes are
single-line by design (the delegate rejects newlines), so the caret always marks the typed line.
All three call sites moved together; the gating is unchanged, so the date/chore pickers still never
yank the content. Accepted trade-off: while typing, Save can sit below the keyboard — dismissing
it grows the viewport back and Save returns.

**Regression test:** `testEditorKeepsTypingLineVisible` asserts the notes box stays between the
sheet's bar and the keyboard's top while typing — and it passes on the smallest iPhone, iPad, in
both appearances, because the caret scroll is computed from the live layout.

### `06cf72f` — the plan extension (docs only)

Extended `Docs/UI-REFRESH-PLAN.md` with **Phases 6–10**, all unbuilt: AX-size text wrapping,
CSV export + reset-all-data, home-list search/filter, local notifications, and the eventual
SwiftUI migration of the home list and editors on top of `ChoreStore`.

---

## 12. Part 9 — the nav-title fixes and Phase 6

### 12.1 `411a462` — the home nav title truncated

**Report:** on a 402 pt iPhone the home title "MyChoreTracker" ellipsized. **Root cause:** the
nav bar centers the title and gives it only the width left over after the four bar buttons —
nothing to do with the title's own size. **Fix:** the title goes left-aligned and the four actions
group right, so the title gets the full leading run.

### 12.2 `6715bd2` — Phase 6: text wraps instead of ellipsizing at AX sizes

At accessibility sizes the home rows and Manage sheet rows clipped their text. `ChoreCell` grew an
`applyContentSizeLayout` pass and the sheet's rows wrap instead of truncating, so a long chore name
or schedule line takes two lines rather than ending in "…". The same commit added
`SceneDelegate.auditShortcutTypesInInfoPlist`: a Debug-only check that the quick-action identifier
in code still matches the one in `Info.plist` — the mismatch the plan had flagged as an audit item
is now caught at launch instead of by hand.

### 12.3 `70172bd` — the nav bar's metrics are pinned

The title fix of §12.1 was still not enough: the bar scaled the title with the text size, so at
AX3 the pinned layout truncated again. The nav bar now pins
`preferredContentSizeCategory = .large` for its own metrics and `Typography.navTitle` drops its
`UIFontMetrics` wrapper — the title keeps its design size at every text size, and the bar's height
stops growing with the type.

---

## 13. Part 10 — Phase 7: CSV export and "Reset all data…"

Two data-shaped additions beside the JSON backup, both in the Manage sheet's Data section:

- **CSV companion export** — `ChoreCSV.swift` is a pure codec (events to rows, deterministic
  column order, quoting rules under test) so a spreadsheet-friendly copy of the same data the JSON
  backup carries. 10 logic tests (`ChoreCSVTests`).
- **"Reset all data…"** — a counted confirmation ("this deletes N events…"), then a wipe that does
  **not** re-seed: `ChoreStore` grew a `dataInitializedKey` so the nine default chores come back
  only on a genuinely fresh install, never after a reset. The home screen's empty state got a
  layout fix in the same commit because the reset finally made that state reachable on a device.

A UI test drives the whole reset path end to end. Logic suite: 39 → 49.

---

## 14. Part 11 — Phase 8: live search and filter on the home list

A search field above the home list filters the fetched results in memory as you type — no refetch,
no Core Data predicate — so the list snaps back to the full set when the field clears. A no-match
state explains itself instead of showing an empty table, and the match count is announced to
VoiceOver (debounced, so typing doesn't spam the rotor). `run-ui-tests.sh` now uninstalls before
installing, so UI tests always start from a freshly seeded store; `testFindChoresBySearch` covers
the filter. UI suite: 10 → 11.

---

## 15. Part 12 — the empty-store guard, and the profiling note

### 15.1 `3b05195` — recording needs a chore type first

With the store emptied by a reset, the home "+" and the Add-event quick action both opened an
editor with nothing to record against. `MainVC.presentAddEventOrGuideToManage` now shows an alert
pointing at Manage Chores when there are no chore types, and the quick-action path routes through
the same guard. The home button gained the `addEventButton` accessibility identifier, and
`testRecordingNeedsAChoreTypeFirst` covers the guide. UI suite: 11 → 12.

### 15.2 `d1aba0c` — the UI suite's runtime, measured and accepted

Docs only: the plan's §17 records the profiling of the ~5-minute UI suite and the decision to
accept the quick-action test's cost as-is rather than restructure it. The suite stays a
verification gate, not a per-change gate; day-to-day runs use `-only-testing`.

---

## 16. Part 13 — Phase 9: local notifications

The last phase: opt-in reminders, all on-device (`UNUserNotificationCenter`, no servers).

- **`NotificationPlan.swift`** — the pure scheduling decisions: notification identifiers, the 9:00
  AM default times, the digest text ("3 chores are overdue", nil at zero), digest gating, the
  per-type body, and `reminderFireDate` (fires only when the due date is today *and* the chosen
  hour is still ahead). No UIKit, no Core Data — so 12 logic tests pin the rules without a
  simulator, the same split `ChoreStatusCalculator` uses.
- **`ReminderScheduler.swift`** — the wrapper: UserDefaults settings, `requestAuthorizationIfNeeded`
  (the one permission prompt, on the first toggle-on, never at launch), and `sync()` — cancel
  everything pending, then rebuild from store state, so no notification can outlive its fact.
- **`ChoreStore.save()` calls `sync()` after every successful write** — that single hook makes
  "rescheduled on Done / archive / edit / reset / import" true with no screen involvement.
- **The Manage sheet's Reminders section** — the digest toggle (subtitle shows the time and the
  live overdue count, from the same `ChoreStatusCalculator` the home Overdue section uses, so the
  digest can never disagree with the list), the Digest Time and Due Reminder Time rows, and one
  toggle per scheduled chore. Denied authorization flips the toggle back and points at Settings.
- **`ReminderDebugScreen.swift`** — a `#if DEBUG` screen listing settings and every pending
  notification, routed by `--debug-notifications`; the Release binary carries zero of its strings.
- **One deviation, recorded in the plan's §18:** per-type reminders share a single "Due Reminder
  Time" row instead of a time per chore — a second control on every chore row wasn't worth it.

The UI test reaches the system permission alert through **SpringBoard's** accessibility tree
(`springboard.alerts`), not the app's — on this iOS 27.2 runtime the alert is not in the app tree.
Logic suite: 49 → 61. UI suite: 12 → 13.

---

## 17. Cross-cutting: the patterns worth stealing

If you take five ideas from this branch into your next app:

1. **Pure logic next to the UI.** `ChoreStatusCalculator`, `SummaryStats`, the elapsed-interval
   formatter, and the backup codecs take values and return values. That split is *why* 61 unit
   tests exist and run in ~1s — you can't unit-test a view controller's internals worth a damn,
   but you can test "3 days past due → `.overdue(days: 3)`".
2. **One owner for shared state.** The global `context` → `ChoreStore.shared`. Every mutation
   goes through one place, so invariants (`mostRecent` re-derivation, notes normalization,
   save-after-write) can't be forgotten by a screen.
3. **Errors are data, not fatal.** `throws` + `do/catch` + `presentStoreError` replaced every
   `fatalError`. A save conflict should show an alert, not kill the app.
4. **Semantic everything.** Semantic colors, asset-catalog light/dark pairs, Dynamic Type text
   styles, `registerForTraitChanges` for re-layout. Dark mode stops being a bug you fix once and
   becomes a property the system maintains.
5. **Verify with harnesses, not vibes.** DEBUG-only screens (`MigrationCheck`,
   `BackupRoundtripCheck`, `DebugVerificationVC`) driven by launch arguments turn "does the
   migration work?" into an automated, screenshot-able test — and `#if DEBUG` + Release-binary
   string scans prove they never ship.

Also worth noting as *taste*: the branch consistently documents **why**, not just what — the
comments explain the iOS 26 scene rule, the sheet-detent choice, the Swift Charts deviation, even
the accepted trade-off of the caret-scroll fix. That's the difference between code that survives
a refactor and code that accumulates "we don't know why this is here" folklore.

---

## 18. File-by-file map (all 59 changed files)

**New — app code (17):**

| File | What it is |
| --- | --- |
| `SceneDelegate.swift` | Scene life cycle: owns the window, quick actions, debug-argument routing (§4) |
| `ChoreStore.swift` | The Core Data stack's single owner; all reads/writes/seeding/undo snapshots (§6.2) |
| `Theme.swift` | Design tokens: spacing, radii, color tokens, Dynamic Type typography (§6.1) |
| `ChoreStatus.swift` | Due-status enums + pure calculator; chip text & VoiceOver phrases (§7.2) |
| `ManageChoresVC.swift` | Manage sheet: add/rename/schedule/archive/delete/reorder + backup section (§7.5, §10.2) |
| `UndoBanner.swift` | Transient "Entry deleted — Undo" banner (§8.5) |
| `SummaryStats.swift` | Pure stats: windows, shares, streaks (§9.1) |
| `SummaryChoreCell.swift` | Summary row: name+count, meta line, stacks at AX sizes (§9.2) |
| `ChoreBackup.swift` | Codable backup DTOs, deterministic encode/decode, atomic import (§10.1) |
| `DebugVerificationVC.swift` | DEBUG-only appearance/Dynamic Type harness + `DebugLaunchOptions` (§6.5) |
| `MigrationCheck.swift` | DEBUG-only v1→current model migration proof (§9.4) |
| `BackupRoundtripCheck.swift` | DEBUG-only export→wipe→import proof (§10.3) |
| `ChoreCSV.swift` | Pure CSV codec for the companion export (§13) |
| `NotificationPlan.swift` | Pure notification decisions: ids, times, digest text, fire dates (§16) |
| `ReminderScheduler.swift` | `UNUserNotificationCenter` wrapper: settings, auth prompt, `sync()` (§16) |
| `ReminderDebugScreen.swift` | DEBUG-only pending-notifications screen (§16) |
| `Assets.xcassets/{Accent,Done,DoneSolid,DueToday,Overdue}.colorset` | Light/dark color pairs (§6.1, §10.5) |

**New — tests & tooling (11 files):** `ChoreTrackerTests/ChoreTrackerUITests.swift` (13 XCUITests),
`ChoreTrackerLogicTests/` (6 files, 61 tests), `Scripts/run-ui-tests.sh`,
`Scripts/run-logic-tests.sh`, two shared `.xcscheme` files (`ChoreTrackerUITest`,
`ChoreTrackerLogicTest`), `Docs/UI-REFRESH-PLAN.md` (the plan + verification log).

**Rewritten:** `MainVC.swift` (§7.3), `SelectedChoreVC.swift` (§8.1), `ChoreDetailsVC.swift`
(§8.2–8.4), `SummaryVC.swift` (§9.2), `ChoreCell.swift` (§7.4), `SelectedChoreCell.swift`
(event rows: relative time leading, absolute date trailing), `AppDelegate.swift` (§4.2).

**Modified:** `Main.storyboard` (semantic colors, empty cell shells, segues removed, Dynamic Type
attributes, accessibility identifiers), `LaunchScreen.storyboard` (1 line), `Info.plist` (scene
manifest, arm64, fonts trimmed, version variable), `project.pbxproj` (hand-registered files — this
project uses the classic format without synchronized groups — plus the two new targets, bundle
id/team, deployment target 17.0), `.gitignore`, `Date+getElapsedInterval.swift` (§6.6),
`ChoreType+CoreDataProperties.swift` (moved in + 4 new `@NSManaged` fields),
`ChoreTracker.xcdatamodeld` (`ChoreTracker2` version, current-version pointer),
`ChoreTracker/Assets.xcassets/Contents.json`.

**Deleted:** `ChoreTypeCell.swift` (dead code), `UIViewExt.swift` (the keyboard frame hack),
six font files (Junction ×3, League Gothic variants ×3).

---

## 19. What did *not* change

- **The app's concept and storage**: local-only Core Data on device; no CloudKit, no server, no
  accounts.
- **UIKit + storyboards as the skeleton**: the home list, chore history, and editor are still
  storyboard scenes with outlets; only their *contents* moved to code.
- **League Gothic** survives — as the nav title only (decision 3).
- **The quick-action string** `com.SJS.ChoreTracker.addChoreEvent` still matches between plist
  and code — and since Phase 6 it's checked at Debug launch by
  `SceneDelegate.auditShortcutTypesInInfoPlist` (§12.2).
- Portrait-only iPhone shape; the nine default chores (now with intervals, and now user-editable).

---

## 20. Verifying it all yourself

```bash
# Build (Debug and Release — Release proves the #if DEBUG harnesses stay excluded)
xcodebuild build -project ChoreTracker.xcodeproj -scheme ChoreTracker \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build

# The 13 UI tests (uninstalls, reinstalls the app on a booted simulator for a fresh store)
./Scripts/run-ui-tests.sh

# The 61 logic tests (~1s once built)
./Scripts/run-logic-tests.sh

# Dark-mode launch through the whole app, no taps needed:
xcrun simctl launch booted com.SJS.ChoreTrackerTest --debug-appearance=dark

# The two proof screens:
xcrun simctl launch booted com.SJS.ChoreTrackerTest --debug-migration-check
xcrun simctl launch booted com.SJS.ChoreTrackerTest --debug-backup-roundtrip

# The notifications screen (Phase 9): settings + every pending notification
xcrun simctl launch booted com.SJS.ChoreTrackerTest --debug-notifications
```

(The bundle id above is the device-testing one from commit `1e4a9b6`; adjust if you change build
settings. `run-ui-tests.sh` reads it from the built app automatically.)

---

## 21. Suggested reading order in the code

If you want to read the branch as code rather than as a diff:

1. This guide's §2 — the 2016 baseline, re-described for a warm restart.
2. `Docs/UI-REFRESH-PLAN.md` — the plan and every phase's verification log (this guide's phase
   sections, §§4–11, map to the plan doc's numbered sections).
3. `SceneDelegate.swift` → `AppDelegate.swift` — the launch story, smallest file first.
4. `ChoreStore.swift` — the data layer everything else leans on.
5. `ChoreStatus.swift` → `Theme.swift` — the two small "vocabulary" files.
6. `MainVC.swift` → `ChoreCell.swift` — the home screen, end to end.
7. `ChoreDetailsVC.swift` — the sheet editor and its keyboard handling (the most comments-per-line
   file in the branch; read the comments).
8. `SummaryStats.swift` → `SummaryVC.swift` — pure math, then the screen that renders it.
9. `ChoreBackup.swift` → `ManageChoresVC.swift` — the backup format, then its UX.
10. `NotificationPlan.swift` → `ReminderScheduler.swift` — the notification rules, then the
    system wrapper that applies them.
11. The test files — they're the executable specification of all the rules above.
