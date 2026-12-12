//
//  MigrationCheck.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

#if DEBUG

import UIKit
import CoreData

/// Verifies the Phase 4 upgrade path end to end: a store written by the *original* model
/// version — the one the shipped App Store build used, still bundled as
/// `ChoreTracker.xcdatamodel` — is seeded, closed, then reopened by the current model with
/// automatic lightweight migration, and every value must survive.
///
/// The check runs against a temporary store file, never the real one, so it is safe on a
/// device that holds real data. Debug-only: compiled out of Release.
///
/// Launch with `--debug-migration-check` (the UI test does exactly this) and the check becomes
/// the root screen, reporting PASS/FAIL on screen.
enum MigrationCheck {

    static let launchArgument = "--debug-migration-check"

    struct Report {
        let passed: Bool
        let lines: [String]
    }

    /// Seeds and migrates. Runs on whatever queue the caller is on — the view controller calls
    /// it from a background queue — because loading a persistent store is asynchronous and the
    /// check waits on it synchronously.
    static func run() -> Report {
        let fileManager = FileManager.default
        let tempURL = fileManager.temporaryDirectory
            .appendingPathComponent("MigrationCheck-\(UUID().uuidString).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? fileManager.removeItem(atPath: tempURL.path + suffix)
            }
        }

        var lines: [String] = []
        var passed = true

        func check(_ description: String, _ condition: Bool) {
            lines.append("\(condition ? "✓" : "✗") \(description)")
            if !condition { passed = false }
        }

        // 1. Write a store with the original (v1) model and seed it the way the old app did:
        //    chore types with a denormalized `mostRecent`, events with dates and notes.
        do {
            try seedOldStore(at: tempURL)
            lines.append("✓ seeded a store with the original model version")
        } catch {
            lines.append("✗ could not seed the original-model store — \(error.localizedDescription)")
            return Report(passed: false, lines: lines)
        }

        // 2. Reopen the same file with the current model. `ChoreStore`'s container settings are
        //    mirrored here: automatic migration with inferred mapping.
        guard let current = openCurrentModel(at: tempURL) else {
            lines.append("✗ the current model could not open the migrated store")
            return Report(passed: false, lines: lines)
        }
        lines.append("✓ the current model opened the old store (lightweight migration)")

        let context = current.viewContext

        // 3. Verify the seeded data survived and the new fields carry their defaults.
        do {
            let types = try context.fetch(ChoreType.fetchRequest())
            check("chore types survived: \(types.count) of 3", types.count == 3)
            check("names survived",
                  types.map { $0.name ?? "?" }.sorted() == ["Alpha", "Beta", "Gamma"])

            let mostRecentOK = types.allSatisfy { type in
                guard let expected = expectedMostRecent[type.name ?? ""] else { return false }
                guard let actual = type.mostRecent as Date? else { return false }
                return abs(actual.timeIntervalSince1970 - expected.timeIntervalSince1970) < 1
            }
            check("`mostRecent` dates survived", mostRecentOK)

            check("new `intervalDays` defaulted to 0", types.allSatisfy { $0.intervalDays == 0 })
            check("new `sortIndex` defaulted to 0", types.allSatisfy { $0.sortIndex == 0 })
            check("new `archivedAt`/`dueDate` defaulted to nil",
                  types.allSatisfy { $0.archivedAt == nil && $0.dueDate == nil })

            let events = try context.fetch(ChoreEvent.fetchRequest())
            check("events survived: \(events.count) of 5", events.count == 5)

            // One comparison covers dates, notes, and the event → type relationship: each event
            // becomes "TypeName-daysAgo-notes" and the multiset must match the fixtures.
            let migrated = events.compactMap { event -> String? in
                guard let date = event.date as Date? else { return nil }
                let days = Int((baseDate.timeIntervalSince1970 - date.timeIntervalSince1970) / 86_400 + 0.5)
                return "\(event.choreType?.name ?? "?")-\(days)-\(event.notes ?? "")"
            }
            check("event dates, notes and chore-type links survived",
                  migrated.count == expectedEventKeys.count
                      && Set(migrated) == Set(expectedEventKeys))
        } catch {
            lines.append("✗ verification fetch failed — \(error.localizedDescription)")
            passed = false
        }

        return Report(passed: passed, lines: lines)
    }

    // MARK: - Fixtures

    private static let baseDate = Date(timeIntervalSince1970: 1_760_000_000)

    private static func date(_ daysAgo: Int) -> Date {
        baseDate.addingTimeInterval(TimeInterval(-daysAgo * 86_400))
    }

    /// Chore type name → expected `mostRecent` after migration.
    private static let expectedMostRecent: [String: Date] = [
        "Alpha": date(1),
        "Beta": date(2),
        "Gamma": date(3)
    ]

    /// The seeded events as "TypeName-daysAgo-notes" keys.
    private static let expectedEventKeys = [
        "Alpha-8-",
        "Alpha-1-scrubbed the top shelf",
        "Beta-9-",
        "Beta-2-",
        "Gamma-3-"
    ]

    // MARK: - Store plumbing

    /// Creates a store at `url` with the bundled original model version and seeds it.
    /// The container is scoped to this function so the store is closed before the migration
    /// check reopens the file.
    private static func seedOldStore(at url: URL) throws {
        guard let modelURL = Bundle.main.url(forResource: "ChoreTracker",
                                             withExtension: "mom",
                                             subdirectory: "ChoreTracker.momd"),
              let oldModel = NSManagedObjectModel(contentsOf: modelURL) else {
            throw NSError(domain: "MigrationCheck", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "the original model version is not in the bundle"])
        }

        let container = NSPersistentContainer(name: "MigrationCheckOld", managedObjectModel: oldModel)
        let description = NSPersistentStoreDescription(url: url)
        description.shouldMigrateStoreAutomatically = true
        container.persistentStoreDescriptions = [description]

        var loadError: Error?
        let loaded = DispatchSemaphore(value: 0)
        container.loadPersistentStores { _, error in
            loadError = error
            loaded.signal()
        }
        _ = loaded.wait(timeout: .now() + 30)
        if let loadError { throw loadError }

        let context = container.viewContext

        func makeType(_ name: String, mostRecent: Date) -> NSManagedObject {
            let type = NSEntityDescription.insertNewObject(forEntityName: "ChoreType", into: context)
            type.setValue(name, forKey: "name")
            type.setValue(mostRecent as NSDate, forKey: "mostRecent")
            return type
        }

        let alpha = makeType("Alpha", mostRecent: date(1))
        let beta = makeType("Beta", mostRecent: date(2))
        let gamma = makeType("Gamma", mostRecent: date(3))

        func makeEvent(_ type: NSManagedObject, daysAgo: Int, notes: String?) {
            let event = NSEntityDescription.insertNewObject(forEntityName: "ChoreEvent", into: context)
            event.setValue(date(daysAgo) as NSDate, forKey: "date")
            event.setValue(notes, forKey: "notes")
            event.setValue(type, forKey: "choreType")
        }

        makeEvent(alpha, daysAgo: 8, notes: nil)
        makeEvent(alpha, daysAgo: 1, notes: "scrubbed the top shelf")
        makeEvent(beta, daysAgo: 9, notes: nil)
        makeEvent(beta, daysAgo: 2, notes: nil)
        makeEvent(gamma, daysAgo: 3, notes: nil)

        try context.save()
    }

    /// Reopens the file at `url` with the app's current model version and automatic migration.
    /// Returns nil when the store cannot be opened or migrated.
    private static func openCurrentModel(at url: URL) -> NSPersistentContainer? {
        let container = NSPersistentContainer(name: "ChoreTracker")
        let description = NSPersistentStoreDescription(url: url)
        description.shouldMigrateStoreAutomatically = true
        description.shouldInferMappingModelAutomatically = true
        container.persistentStoreDescriptions = [description]

        var loadError: Error?
        let loaded = DispatchSemaphore(value: 0)
        container.loadPersistentStores { _, error in
            loadError = error
            loaded.signal()
        }
        _ = loaded.wait(timeout: .now() + 30)
        return loadError == nil ? container : nil
    }
}

/// The check screen: runs the check when it appears and reports the result, so a UI test can
/// assert it without any tapping. Debug-only.
final class MigrationCheckViewController: UIViewController {

    private let statusLabel = UILabel()
    private let detailStack = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Migration Check"
        view.backgroundColor = .systemBackground

        statusLabel.font = .preferredFont(forTextStyle: .title2)
        statusLabel.textColor = .secondaryLabel
        statusLabel.text = "Running…"
        statusLabel.numberOfLines = 0
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.accessibilityIdentifier = "migrationResult"

        let note = Typography.label(Typography.footnote, color: .secondaryLabel)
        note.text = "Writes a temporary store with the original model version, closes it, then reopens it with the current model. Your real data is not touched."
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

        // Loading stores is asynchronous and the check waits on it, so it runs off the main
        // thread; the result lands back on the main thread for the UI test to read.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let report = MigrationCheck.run()
            DispatchQueue.main.async {
                self?.show(report)
            }
        }
    }

    private func show(_ report: MigrationCheck.Report) {
        statusLabel.text = report.passed ? "Migration check passed" : "Migration check FAILED"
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