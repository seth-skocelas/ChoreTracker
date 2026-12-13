//
//  MainVC.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 11/20/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

/// Home screen: the chore list grouped into due-status sections, with a sort menu in the nav bar,
/// a one-tap Done button (and swipe) on every row, a Manage Chores sheet, a search field that
/// filters the list live, and an empty state.
///
/// The list is fetched and grouped on each reload instead of riding an
/// `NSFetchedResultsController`: the section model is derived state (status plus sort mode), and
/// the list is small, so a plain fetch keeps the grouping logic in one readable place. Search
/// narrows that same fetched list in memory — the notes live on events, not the type — so the
/// grouping and sort logic stays in this one place and filtering composes with it for free.
class MainVC: UIViewController, UITableViewDelegate, UITableViewDataSource, UISearchBarDelegate {

    /// How the chores inside each section are ordered. Persisted, so the choice survives relaunch.
    enum SortMode: String, CaseIterable {
        case mostRecent
        case name
        case dueDate
        case leastOften

        var title: String {
            switch self {
            case .mostRecent: return "Most Recent"
            case .name: return "Name"
            case .dueDate: return "Due Date"
            case .leastOften: return "Least Often"
            }
        }
    }

    private static let sortModeKey = "MainVC.sortMode"

    @IBOutlet weak var tableView: UITableView!

    private let store = ChoreStore.shared
    private var sortMode: SortMode = .mostRecent {
        didSet { UserDefaults.standard.set(sortMode.rawValue, forKey: Self.sortModeKey) }
    }

    /// One display section: its header plus the chores that belong in it, already ordered.
    private struct Section {
        let choreSection: ChoreSection
        let chores: [ChoreType]
    }
    private var sections: [Section] = []

    /// The search field's live text. Filtering matches chore names and the note preview (the most
    /// recent event's notes) against the trimmed, lowercased query.
    private var searchText = ""
    /// How many active chore types the store holds. The empty state uses it to tell "no chores
    /// yet" (the store holds none) apart from "nothing matches the search".
    private var activeChoreCount = 0
    /// The debounced VoiceOver announcement of the match count, so typing doesn't queue one per
    /// keystroke.
    private var matchAnnouncement: DispatchWorkItem?

    /// Live search over chore names and note previews. It sits below the nav bar rather than in
    /// it: the bar already carries the title and four actions, and §13 measured only ~30 pt of
    /// title clearance on the narrowest supported screen — a fifth button would push the title
    /// back into truncation. Persistent (not a pull-down) so the feature is discoverable and the
    /// UI test can reach it without a gesture.
    private lazy var searchBar: UISearchBar = {
        let bar = UISearchBar()
        bar.placeholder = "Search chores"
        bar.accessibilityIdentifier = "choreSearchField"
        // The focusable element XCUI/UI tests reach is the bar's text field, not the bar itself.
        bar.searchTextField.accessibilityIdentifier = "choreSearchField"
        bar.showsCancelButton = false
        bar.delegate = self
        bar.translatesAutoresizingMaskIntoConstraints = false
        return bar
    }()

    /// What the empty state's single action does: add chores (the store holds none) or clear the
    /// search (nothing matched). Set by `updateEmptyState`, dispatched by `emptyStateTapped`.
    private enum EmptyStateAction {
        case addChores
        case clearSearch
    }
    private var emptyStateAction: EmptyStateAction = .addChores
    private var emptyStateLabel: UILabel?
    private var emptyStateButton: UIButton?

    private let sortItem = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"),
                                           primaryAction: nil,
                                           menu: nil)

    /// Set while the editor opens from a long press, so the row selection that follows is ignored.
    private var suppressSelection = false

    private lazy var emptyStateView: UIView = makeEmptyStateView()

    override func viewDidLoad() {
        super.viewDidLoad()

        tableView.delegate = self
        tableView.dataSource = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 72

        sortItem.accessibilityLabel = "Sort"
        sortItem.menu = sortMenu

        // All four actions share the trailing side so the title owns the left of the bar.
        // The bar renders rightBarButtonItems right-to-left, so the array runs add, sort,
        // summary, manage — painting Manage … Summary … Sort … + left-to-right. The "+"
        // (log an event) stays rightmost; the editor is a sheet presented in code, so its
        // button is built here instead of via a segue.
        let addItem = UIBarButtonItem(barButtonSystemItem: .add,
                                      target: self,
                                      action: #selector(openAddEditor))
        // The UI test taps this by identifier: the system "+" label is shared with the Manage
        // sheet's add button, so a label-only query is ambiguous.
        addItem.accessibilityIdentifier = "addEventButton"
        let summaryItem = UIBarButtonItem(title: nil,
                                          image: UIImage(systemName: "chart.bar"),
                                          target: self,
                                          action: #selector(openSummary))
        summaryItem.accessibilityLabel = "Summary"
        let manageItem = UIBarButtonItem(image: UIImage(systemName: "slider.horizontal.3"),
                                         primaryAction: UIAction(title: "Manage") { [weak self] _ in
                                             self?.openManageChores()
                                         })
        manageItem.accessibilityLabel = "Manage"
        navigationItem.rightBarButtonItems = [addItem, sortItem, summaryItem, manageItem]

        // iOS 27.2 aligns the nav title natively; older systems keep the centered title,
        // which still fits now that nothing sits to its left.
        if #available(iOS 27.2, *) {
            navigationItem.titleAlignment = .leading
        }

        // The bar is chrome, not content: pin its metrics to the default content size so the
        // title and the four actions keep their design sizes at every Dynamic Type setting.
        // Left to scale, title and action pill grow together and squeeze "MyChoreTracker"
        // into truncation at the accessibility sizes — measured at ~119 pt of title against
        // ~91 pt of space on the narrowest supported screen (iPhone 17e) at ax-xxxl.
        navigationController?.navigationBar.traitOverrides.preferredContentSizeCategory = .large

        if let saved = UserDefaults.standard.string(forKey: Self.sortModeKey),
           let mode = SortMode(rawValue: saved) {
            sortMode = mode
        }

        view.addSubview(emptyStateView)
        NSLayoutConstraint.activate([
            emptyStateView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])

        // The search field sits below the nav bar and the list starts beneath it. The storyboard
        // pinned the table's top to the (deprecated) top layout guide; that constraint is replaced
        // so the search field owns the space above the list. Added after the empty state so the
        // field stays frontmost — and tappable — over it.
        view.addSubview(searchBar)
        for constraint in view.constraints
        where constraint.firstItem === tableView && constraint.firstAttribute == .top {
            view.removeConstraint(constraint)
        }
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.sm),
            searchBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.md),
            searchBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.md),
            tableView.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: Theme.Spacing.sm),
        ])

        guard let loadError = store.loadError else {
            seedIfNeeded()
            reloadSections()
            return
        }
        presentStoreError(loadError)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Edits made in the manage sheet, the details screen, or the selected-chore list show up
        // here; the flag also clears the long-press selection suppression from that round trip.
        suppressSelection = false
        reloadSections()
    }

    // MARK: - Data

    /// Seeds the starting chore list on a brand-new store, and gives an upgraded store its manual
    /// order. A failure is shown rather than swallowed, because a fetch error used to be answered
    /// with "no chores exist", which seeded a second copy of the list over a store that merely
    /// could not be read.
    ///
    /// The seed list is for a brand-new store only: once the store has deliberately held data —
    /// seeded, imported, or reset — an empty store is the user's choice, not a first launch.
    private func seedIfNeeded() {
        do {
            if try store.hasChoreTypes() == false && !store.isDataInitialized {
                try store.seedDefaultChoreTypes()
            }
            try store.assignSortIndicesIfNeeded()
        } catch {
            presentStoreError(error)
        }
    }

    /// Rebuilds the section model: group every active chore by its due status, drop empty
    /// sections, and order within each section by the current sort mode. Internal (not private)
    /// so the scene delegate can refresh the home list after the quick-action editor sheet saves.
    func reloadSections() {
        guard store.isAvailable else { return }
        do {
            let allChores = try store.activeChoreTypes()
            activeChoreCount = allChores.count
            // Search narrows the fetched list before grouping, so a section whose rows are all
            // filtered out collapses and the sort order is untouched; an empty query is the full
            // list. Matching is in memory (the list is small, and the notes live on events, not
            // the type), which keeps the grouping logic in this one place.
            let query = normalizedQuery
            let visibleChores = query.isEmpty ? allChores : allChores.filter { matches($0, query) }
            var grouped: [ChoreSection: [ChoreType]] = [:]
            for chore in visibleChores {
                grouped[ChoreStatusCalculator.status(for: chore).section, default: []].append(chore)
            }
            sections = ChoreSection.allCases.compactMap { section in
                guard let chores = grouped[section], !chores.isEmpty else { return nil }
                return Section(choreSection: section, chores: sortChores(chores))
            }
        } catch {
            presentStoreError(error)
        }
        tableView.reloadData()
        updateEmptyState()
    }

    /// The trimmed, lowercased search query.
    private var normalizedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Whether a chore matches the query: its name, or the note preview the row shows (the most
    /// recent event's notes).
    private func matches(_ chore: ChoreType, _ query: String) -> Bool {
        if (chore.name ?? "").lowercased().contains(query) { return true }
        let notes = (try? store.mostRecentEvent(for: chore))?.notes ?? ""
        return notes.lowercased().contains(query)
    }

    /// Orders the chores inside one section. Ties always fall back to the name, so the list never
    /// jitters between reloads.
    private func sortChores(_ chores: [ChoreType]) -> [ChoreType] {
        func byName(_ lhs: ChoreType, _ rhs: ChoreType) -> Bool {
            (lhs.name ?? "") < (rhs.name ?? "")
        }
        switch sortMode {
        case .mostRecent:
            return chores.sorted { lhs, rhs in
                let l = lhs.mostRecent.map { $0 as Date }
                let r = rhs.mostRecent.map { $0 as Date }
                switch (l, r) {
                case let (left?, right?): return left > right
                case let (left?, nil): return true
                case (nil, let right?): return false
                case (nil, nil): return byName(lhs, rhs)
                }
            }
        case .name:
            return chores.sorted(by: byName)
        case .dueDate:
            return chores.sorted { lhs, rhs in
                let l = ChoreStatusCalculator.status(for: lhs).dueDate
                let r = ChoreStatusCalculator.status(for: rhs).dueDate
                switch (l, r) {
                case let (left?, right?): return left < right
                case let (left?, nil): return true
                case (nil, let right?): return false
                case (nil, nil): return byName(lhs, rhs)
                }
            }
        case .leastOften:
            // Longest interval first — done least often — with unscheduled chores last.
            return chores.sorted { lhs, rhs in
                let l = lhs.intervalDays
                let r = rhs.intervalDays
                guard l != r else { return byName(lhs, rhs) }
                if l == 0 { return false }
                if r == 0 { return true }
                return l > r
            }
        }
    }

    // MARK: - Table view data source

    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].choreSection.title
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].chores.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "ChoreCell", for: indexPath) as? ChoreCell else {
            return UITableViewCell()
        }
        let chore = sections[indexPath.section].chores[indexPath.row]
        let recentEvent = try? store.mostRecentEvent(for: chore)
        cell.configureCell(choreType: chore,
                           recentEvent: recentEvent,
                           status: ChoreStatusCalculator.status(for: chore))
        cell.onDone = { [weak self] in self?.markDone(chore) }
        cell.onLongPress = { [weak self] in
            guard let self else { return }
            self.suppressSelection = true
            // Long press opens the editor scoped to the pressed chore. The sheet does not
            // re-trigger viewDidAppear, so the selection suppression is cleared when it dismisses.
            self.presentChoreEditor(choreType: chore,
                                    onChanges: { [weak self] in self?.reloadSections() },
                                    onDismiss: { [weak self] in self?.suppressSelection = false })
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard !suppressSelection else { return }
        let chore = sections[indexPath.section].chores[indexPath.row]
        performSegue(withIdentifier: "SelectedChoreVC", sender: chore)
    }

    /// Swipe a row left to log it done — the same action as the row's Done button.
    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let chore = sections[indexPath.section].chores[indexPath.row]
        let done = UIContextualAction(style: .normal, title: "Done") { [weak self] _, _, succeed in
            self?.markDone(chore)
            succeed(true)
        }
        done.backgroundColor = Theme.doneSolid
        done.image = UIImage(systemName: "checkmark")
        return UISwipeActionsConfiguration(actions: [done])
    }

    /// One-tap Done: logs today's entry for the chore, then refreshes so the row moves to the
    /// section its new log puts it in.
    private func markDone(_ chore: ChoreType) {
        do {
            try store.logEvent(for: chore)
        } catch {
            presentStoreError(error)
            return
        }
        reloadSections()
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        // Only the push to the selected-chore history remains a segue; the editor is presented as
        // a sheet in code now, so it no longer appears here.
        if segue.identifier == "SelectedChoreVC",
           let destination = segue.destination as? SelectedChoreVC,
           let chore = sender as? ChoreType {
            destination.itemToEdit = chore
        }
    }

    // MARK: - Add editor

    /// The nav-bar "+" logs an event for any chore, so the editor's picker keeps every type.
    /// (A long press on a row opens the same sheet pre-scoped to that chore.)
    @objc private func openAddEditor() {
        presentAddEventOrGuideToManage()
    }

    /// Entry point for the home screen's "log a chore event" actions: the nav-bar "+" and the
    /// Home Screen quick action (the scene delegate routes through here). Recording an event
    /// needs a chore type to record against, so with no active chore types the editor's picker
    /// would be empty — a dead end. Guide to Manage Chores instead, which is where chore types
    /// are added. `activeChoreCount` is the same value the empty state keys off, so the guard
    /// fires exactly when the home list shows "No chores yet".
    func presentAddEventOrGuideToManage() {
        guard activeChoreCount > 0 else {
            guideToAddChoreType()
            return
        }
        presentChoreEditor(onChanges: { [weak self] in self?.reloadSections() })
    }

    /// Explains that an event needs a chore type, and offers the Manage sheet — where chore
    /// types are added — as the way forward. The sheet opens only once the alert's dismissal has
    /// settled, so a presentation never collides with the dismissal animation.
    private func guideToAddChoreType() {
        let alert = UIAlertController(
            title: "No Chore Types Yet",
            message: "Recording a chore needs a chore type to log against. Add one in Manage Chores first.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Manage Chores", style: .default) { [weak self] _ in
            self?.presentWhenReady { [weak self] in self?.openManageChores() }
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    /// Runs `action` once nothing is being presented any more, polling briefly while a dismissal
    /// animation (the guidance alert's, typically) is still in flight. Mirrors the manage sheet's
    /// helper of the same name.
    private var presentRetryCount = 0

    private func presentWhenReady(action: @escaping () -> Void) {
        guard presentedViewController == nil else {
            guard presentRetryCount < 20 else {
                presentRetryCount = 0
                return
            }
            presentRetryCount += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.presentWhenReady(action: action)
            }
            return
        }
        presentRetryCount = 0
        action()
    }

    // MARK: - Sort menu

    private var sortMenu: UIMenu {
        UIMenu(title: "Sort Chores", children: SortMode.allCases.map { mode in
            UIAction(title: mode.title,
                     state: mode == sortMode ? .on : .off,
                     handler: { [weak self] _ in
                         guard let self, self.sortMode != mode else { return }
                         self.sortMode = mode
                         // Rebuild the menu so the checkmark moves to the new choice.
                         self.sortItem.menu = self.sortMenu
                         self.reloadSections()
                     })
        })
    }

    // MARK: - Summary screen

    /// Pushes the week/month insight screen. Built in code — the 2016 storyboard scene this
    /// file once served was never wired up and is gone.
    @objc private func openSummary() {
        navigationController?.pushViewController(SummaryVC(), animated: true)
    }

    // MARK: - Manage sheet

    @objc private func openManageChores() {
        let manage = ManageChoresVC()
        manage.onChanges = { [weak self] in self?.reloadSections() }
        let nav = UINavigationController(rootViewController: manage)
        nav.modalPresentationStyle = .pageSheet
        nav.sheetPresentationController?.detents = [.medium(), .large()]
        present(nav, animated: true)
    }

    // MARK: - Empty state

    /// Shown when the store holds no active chore types at all: a centered prompt with the one
    /// action that fixes it.
    private func makeEmptyStateView() -> UIView {
        let container = UIView()
        // Auto Layout drives this view (it is pinned to the safe area in viewDidLoad); leaving
        // translatesAutoresizingMaskIntoConstraints on would lock its zero frame in place and the empty
        // state would never be visible.
        container.translatesAutoresizingMaskIntoConstraints = false
        container.isHidden = true

        let symbol = UIImageView(image: UIImage(systemName: "checklist"))
        symbol.tintColor = .secondaryLabel
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .light)
        symbol.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = "No chores yet"
        label.font = .preferredFont(forTextStyle: .headline)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        emptyStateLabel = label

        let button = UIButton(type: .system)
        button.setTitle("Add Chores", for: .normal)
        button.titleLabel?.font = .preferredFont(forTextStyle: .body)
        button.addTarget(self, action: #selector(emptyStateTapped), for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        emptyStateButton = button

        let stack = UIStackView(arrangedSubviews: [symbol, label, button])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.md
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: Theme.Spacing.lg),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -Theme.Spacing.lg),
        ])
        return container
    }

    /// The centered prompt shows only when nothing is left to list: a store that holds no chores
    /// at all ("No chores yet" → add chores), or a search that matched nothing ("No chores match
    /// …" → clear the search). A non-empty list hides it.
    private func updateEmptyState() {
        guard sections.isEmpty else {
            emptyStateView.isHidden = true
            return
        }
        emptyStateView.isHidden = false
        if activeChoreCount == 0 {
            emptyStateLabel?.text = "No chores yet"
            emptyStateButton?.setTitle("Add Chores", for: .normal)
            emptyStateAction = .addChores
        } else {
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            emptyStateLabel?.text = "No chores match \"\(query)\""
            emptyStateButton?.setTitle("Clear Search", for: .normal)
            emptyStateAction = .clearSearch
        }
    }

    // MARK: - Search

    /// The empty state's single action depends on why the list is empty: add chores (the store
    /// holds none) or clear the search (nothing matched).
    @objc private func emptyStateTapped() {
        switch emptyStateAction {
        case .addChores:
            openManageChores()
        case .clearSearch:
            clearSearch()
        }
    }

    /// Empties the search field and restores the full list.
    private func clearSearch() {
        guard !searchText.isEmpty else { return }
        searchText = ""
        searchBar.text = ""
        reloadSections()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        self.searchText = searchText
        // In-place filtering: the same table reloads with the narrowed sections, so typing never
        // flashes a controller swap or a blank frame.
        reloadSections()
        scheduleMatchAnnouncement()
    }

    /// VoiceOver hears the match count once typing settles, not on every keystroke.
    private func scheduleMatchAnnouncement() {
        matchAnnouncement?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.announceMatchCount() }
        matchAnnouncement = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: task)
    }

    private func announceMatchCount() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        let count = sections.reduce(0) { $0 + $1.chores.count }
        let message: String
        switch count {
        case 0: message = "No chores match \"\(query)\""
        case 1: message = "1 chore matches \"\(query)\""
        default: message = "\(count) chores match \"\(query)\""
        }
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}