//
//  BackupRoundtripCheck.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

#if DEBUG

import UIKit

/// Verifies the Phase 5 backup story end to end against the real store: export the
/// store's contents to JSON, wipe the store, import the file back through the same
/// code path the Import button uses, and check that every chore, event, date and
/// note survived. This is the plan's acceptance criterion — "export → wipe →
/// import restores the same counts" — proven on screen.
///
/// The import it exercises is atomic (validate first, one save, rollback on
/// failure), so a failing check cannot leave the store half-wiped; and an empty
/// store is seeded with the app's own first-launch defaults first, so the round
/// trip is meaningful even on a fresh simulator.
///
/// Debug-only: compiled out of Release. Launch with `--debug-backup-roundtrip`
/// (the UI test does exactly this) and the check becomes the root screen.
enum BackupRoundtripCheck {

    static let launchArgument = "--debug-backup-roundtrip"

    struct Report {
        let passed: Bool
        let lines: [String]
    }

    static func run() -> Report {
        let store = ChoreStore.shared
        var lines: [String] = []
        var passed = true

        func check(_ description: String, _ condition: Bool) {
            lines.append("\(condition ? "✓" : "✗") \(description)")
            if !condition { passed = false }
        }

        guard store.isAvailable else {
            return Report(passed: false,
                          lines: ["✗ the store could not load — \(store.loadError?.localizedDescription ?? "unknown")"])
        }

        do {
            // 1. Make the round trip meaningful on a fresh store: the same defaults
            //    first launch seeds, plus one noted fixture event when there are no
            //    events at all, so dates and notes are exercised too.
            if try store.hasChoreTypes() == false {
                try store.seedDefaultChoreTypes()
                lines.append("✓ seeded an empty store with the first-launch defaults")
            }
            if try store.fetch(ChoreEvent.fetchRequest()).isEmpty,
               let firstType = try store.activeChoreTypes().first {
                _ = try store.logEvent(for: firstType, notes: "round-trip fixture")
                lines.append("✓ logged one fixture event so dates and notes are exercised")
            }

            let beforeTypes = try store.fetch(ChoreType.fetchRequest())
            let beforeEvents = try store.fetch(ChoreEvent.fetchRequest())
            let beforeDescriptor = descriptor(types: beforeTypes, events: beforeEvents)
            lines.append("✓ store holds \(beforeTypes.count) chore types and \(beforeEvents.count) events")

            // 2. Export through the same encoding the Export button uses.
            let data = try store.exportBackupData()
            check("exported \(beforeTypes.count) types and \(beforeEvents.count) events to JSON (\(data.count) bytes)",
                  !data.isEmpty)

            // 3. Wipe, then import the file back through the same path the Import
            //    button uses (decode → validate → atomic replace).
            let restored = try store.importBackupData(data)
            lines.append("✓ wiped the store and imported \(restored.typeCount) types and \(restored.eventCount) events back")

            // 4. Compare: counts, and the full state — names, schedules, manual
            //    order, archived state, dates, notes, and event → type links.
            let afterTypes = try store.fetch(ChoreType.fetchRequest())
            let afterEvents = try store.fetch(ChoreEvent.fetchRequest())
            check("counts restored: \(afterTypes.count) chore types and \(afterEvents.count) events",
                  afterTypes.count == beforeTypes.count && afterEvents.count == beforeEvents.count)

            let afterDescriptor = descriptor(types: afterTypes, events: afterEvents)
            check("names, schedules, order, archived state, dates, notes and type links survived",
                  Set(afterDescriptor) == Set(beforeDescriptor))
        } catch {
            lines.append("✗ the round trip failed — \(error.localizedDescription)")
            passed = false
        }

        return Report(passed: passed, lines: lines)
    }

    /// One comparable string per chore type and per event. Dates compare to the
    /// millisecond — the JSON round trip is exact, so anything looser would hide a
    /// real precision loss.
    private static func descriptor(types: [ChoreType], events: [ChoreEvent]) -> [String] {
        var lines: [String] = []
        for type in types {
            let due = type.dueDate.map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "-"
            let archived = type.archivedAt != nil ? "archived" : "active"
            let mostRecent = (type.mostRecent as Date?).map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "-"
            lines.append("type|\(type.name ?? "?")|\(type.intervalDays)|\(type.sortIndex)|\(due)|\(archived)|\(mostRecent)")
        }
        for event in events {
            let date = (event.date as Date?).map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "-"
            lines.append("event|\(event.choreType?.name ?? "?")|\(date)|\(event.notes ?? "")")
        }
        return lines
    }
}

/// The check screen: runs the check when it appears and reports the result, so a UI
/// test can assert it without any tapping. Debug-only. Mirrors
/// `MigrationCheckViewController`.
final class BackupRoundtripCheckViewController: UIViewController {

    private let statusLabel = UILabel()
    private let detailStack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Backup Round-Trip"
        view.backgroundColor = .systemBackground

        statusLabel.font = .preferredFont(forTextStyle: .title2)
        statusLabel.textColor = .secondaryLabel
        statusLabel.text = "Running…"
        statusLabel.numberOfLines = 0
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.accessibilityIdentifier = "backupResult"

        let note = Typography.label(Typography.footnote, color: .secondaryLabel)
        note.text = "Exports this store to JSON, wipes it, and imports the backup back through the same code the Import button uses. The import is atomic, so a failure cannot leave the store half-wiped."
        note.numberOfLines = 0

        detailStack.axis = .vertical
        detailStack.spacing = Theme.Spacing.xs

        let stack = UIStackView(arrangedSubviews: [statusLabel, note, detailStack])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.md
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.lg),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.md),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.md),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        // The check runs against the shared store's view context on the main thread
        // (Core Data contexts are not thread-safe); deferring one run-loop pass also
        // lets the store's asynchronous load finish before the check fetches.
        DispatchQueue.main.async { [weak self] in
            let report = BackupRoundtripCheck.run()
            self?.show(report)
        }
    }

    private func show(_ report: BackupRoundtripCheck.Report) {
        statusLabel.text = report.passed ? "Backup round-trip passed" : "Backup round-trip FAILED"
        statusLabel.textColor = report.passed ? Theme.done : Theme.overdue
        for line in report.lines {
            let label = Typography.label(Typography.footnote, color: .secondaryLabel)
            label.text = line
            label.numberOfLines = 0
            detailStack.addArrangedSubview(label)
        }
    }
}

#endif