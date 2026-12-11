//
//  ViewController.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 11/20/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

/// The selected chore's history: a summary header (last done, entry count, schedule) over the
/// logged entries grouped by month. Every row is tappable and opens the entry editor as a sheet;
/// deleting an entry there offers undo on this screen.
///
/// Like the home list, the events are fetched and grouped on each reload instead of riding an
/// `NSFetchedResultsController`: the month sections are derived state (a sort direction plus a
/// calendar grouping), and a per-chore history is small enough that a plain fetch keeps the
/// grouping in one readable place.
class SelectedChoreVC: UIViewController, UITableViewDelegate, UITableViewDataSource {

    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var segment: UISegmentedControl!

    private let store = ChoreStore.shared

    /// One month's worth of entries, already in display order. `undated` is true for the trailing
    /// bucket of legacy events that predate the date-stamping fix and carry no date.
    private struct MonthSection {
        let title: String
        let events: [ChoreEvent]
        let undated: Bool
    }
    private var sections: [MonthSection] = []

    var itemToEdit: ChoreType?

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    override func viewDidLoad() {
        super.viewDidLoad()

        tableView.delegate = self
        tableView.dataSource = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64

        title = itemToEdit?.name

        // The storyboard's "+" used to drive a push segue; the editor is now a sheet presented in
        // code, so the button is built here and scoped to this chore.
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add,
                                                           target: self,
                                                           action: #selector(openAddEditor))

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (vc: SelectedChoreVC, _) in
            vc.updateHeader()
        }

        guard let loadError = store.loadError else {
            reloadEvents()
            return
        }
        presentStoreError(loadError)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Entries added or edited in the sheet show up here; the sheet does not re-trigger this
        // on its own because the presenter stays visible behind it.
        reloadEvents()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }

    // MARK: - Loading

    /// Whether the segment reads "Most Recent" (newest first) or "Oldest".
    private var isAscending: Bool { segment.selectedSegmentIndex == 1 }

    private func reloadEvents() {
        guard store.isAvailable, let choreType = itemToEdit else { return }
        do {
            let request: NSFetchRequest<ChoreEvent> = ChoreEvent.fetchRequest()
            // Matched on the relationship rather than the type's name, so events of two types that
            // happen to share a name cannot mix. Date-stamped and undated events are separated
            // after the fetch so legacy nil-date entries land in their own bucket instead of
            // crashing the month grouping.
            request.predicate = NSPredicate(format: "choreType = %@", choreType)
            let events = try store.fetch(request)

            let dated: [(date: Date, event: ChoreEvent)] = events.compactMap { event in
                guard let date = event.date as Date? else { return nil }
                return (date, event)
            }
            let undated = events.filter { ($0.date as Date?) == nil }
            let sorted = dated.sorted { isAscending ? $0.date < $1.date : $0.date > $1.date }

            sections = groupByMonth(sorted)
            if !undated.isEmpty {
                sections.append(MonthSection(title: sectionTitle("No Date", count: undated.count),
                                             events: undated,
                                             undated: true))
            }
        } catch {
            presentStoreError(error)
        }
        tableView.reloadData()
        updateHeader()
    }

    /// Groups date-stamped events into month sections, preserving the sorted order. The sort is
    /// applied here as well as at the fetch so the grouping never depends on how Core Data orders
    /// a nil-valued sort key.
    private func groupByMonth(_ dated: [(date: Date, event: ChoreEvent)]) -> [MonthSection] {
        let calendar = Calendar.current
        var order: [Date] = []
        var grouped: [Date: [(date: Date, event: ChoreEvent)]] = [:]
        for pair in dated {
            let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: pair.date))
                ?? pair.date
            if grouped[monthStart] == nil {
                order.append(monthStart)
                grouped[monthStart] = []
            }
            grouped[monthStart]?.append(pair)
        }
        return order.map { monthStart in
            let items = grouped[monthStart] ?? []
            return MonthSection(title: sectionTitle(Self.monthFormatter.string(from: monthStart),
                                                    count: items.count),
                                events: items.map { $0.event },
                                undated: false)
        }
    }

    private func sectionTitle(_ base: String, count: Int) -> String {
        "\(base) · \(count) \(count == 1 ? "entry" : "entries")"
    }

    // MARK: - Header

    /// Rebuilds the summary header (last done, entry count, schedule) and sizes it for the
    /// current text size. Called after every reload and whenever the content-size category moves.
    private func updateHeader() {
        guard let choreType = itemToEdit else { return }

        let allDates = sections.flatMap { section in
            section.events.compactMap { $0.date as Date? }
        }
        let lastDone = allDates.max()
        let count = sections.reduce(0) { $0 + $1.events.count }

        let lastLine = Typography.label(Typography.headline)
        lastLine.text = lastDone.map { "Last done \($0.getElapsedInterval())" } ?? "Never logged"

        let scheduleText: String
        if choreType.intervalDays == 1 {
            scheduleText = "every day"
        } else if choreType.intervalDays > 1 {
            scheduleText = "every \(choreType.intervalDays) days"
        } else {
            scheduleText = "no schedule"
        }
        let detailLine = Typography.label(Typography.subheadline, color: .secondaryLabel)
        detailLine.text = "\(count) \(count == 1 ? "entry" : "entries") · \(scheduleText)"

        let stack = UIStackView(arrangedSubviews: [lastLine, detailLine])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false

        let header = UIView()
        header.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: header.topAnchor, constant: Theme.Spacing.sm),
            stack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -Theme.Spacing.sm),
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: Theme.Spacing.xs),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor,
                                            constant: -Theme.Spacing.xs),
        ])

        let width = tableView.bounds.width > 0 ? tableView.bounds.width : view.bounds.width
        guard width > 0 else { return }
        let fitting = header.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        header.frame = CGRect(x: 0, y: 0, width: width, height: fitting.height)
        tableView.tableHeaderView = header
    }

    // MARK: - Table view data source

    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].title
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].events.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: "SelectedChoreCell", for: indexPath) as? SelectedChoreCell else {
            return UITableViewCell()
        }
        cell.configureCell(chore: sections[indexPath.section].events[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let event = sections[indexPath.section].events[indexPath.row]
        presentEditor(forEdit: event)
    }

    // MARK: - Editor presentation

    @objc private func openAddEditor() {
        presentEditor(forAddOfType: itemToEdit)
    }

    /// Presents the entry editor as a sheet, wiring the presenter's refresh and the undo banner.
    private func presentEditor(forEdit event: ChoreEvent) {
        presentChoreEditor(event: event,
                           onChanges: { [weak self] in self?.reloadEvents() },
                           onEventDeleted: { [weak self] snapshot in self?.offerUndo(of: snapshot) })
    }

    private func presentEditor(forAddOfType choreType: ChoreType?) {
        presentChoreEditor(choreType: choreType,
                           onChanges: { [weak self] in self?.reloadEvents() })
    }

    /// Offers to restore a deleted entry after the editor sheet has gone.
    private func offerUndo(of snapshot: ChoreStore.EventSnapshot) {
        showUndoBanner(message: "Entry deleted") { [weak self] in
            guard let self else { return }
            do {
                try self.store.restore(snapshot: snapshot)
                self.reloadEvents()
            } catch {
                self.presentStoreError(error)
            }
        }
    }

    @IBAction func segmentChanged(_ sender: Any) {
        reloadEvents()
    }

}
