//
//  ChoreStore.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/7/25.
//  Copyright © 2025 Seth Skocelas. All rights reserved.
//

import CoreData
import UIKit

/// The single owner of the Core Data stack.
///
/// Screens go through this instead of the app delegate's container or the global `context` the
/// app used to share, so a store that cannot load or a save that cannot complete is reported to
/// the user rather than terminating the process with `fatalError`.
final class ChoreStore {

    static let shared = ChoreStore()

    /// Set when `loadPersistentStores` fails. The app keeps running and shows the failure.
    private(set) var loadError: Error?

    var isAvailable: Bool { loadError == nil }

    let container: NSPersistentContainer

    var viewContext: NSManagedObjectContext { container.viewContext }

    private init() {
        let container = NSPersistentContainer(name: "ChoreTracker")
        // Installed copies of the app carry a store written by an earlier model version. The
        // store descriptions ask Core Data to migrate them rather than fail to open.
        for description in container.persistentStoreDescriptions {
            description.shouldMigrateStoreAutomatically = true
            description.shouldInferMappingModelAutomatically = true
        }
        var loadError: Error?
        container.loadPersistentStores { _, error in
            loadError = error
        }
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        container.viewContext.automaticallyMergesChangesFromParent = true
        self.container = container
        self.loadError = loadError
    }

    // MARK: - Fetching

    func fetch<T: NSManagedObject>(_ request: NSFetchRequest<T>) throws -> [T] {
        try viewContext.fetch(request)
    }

    /// The most recent logged event for a chore type, or nil when it has never been logged.
    ///
    /// Matched on the relationship rather than the type's name, so two types with the same name
    /// cannot borrow each other's events. Returns nil instead of inserting a throwaway
    /// `ChoreEvent`, which used to leave empty events in the shared context for the next save to
    /// persist.
    func mostRecentEvent(for choreType: ChoreType) throws -> ChoreEvent? {
        let request: NSFetchRequest<ChoreEvent> = ChoreEvent.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
        request.predicate = NSPredicate(format: "choreType = %@ AND date != nil", choreType)
        request.fetchLimit = 1
        return try fetch(request).first
    }

    // MARK: - Saving

    /// Saves the view context. A no-op when nothing has changed.
    func save() throws {
        guard viewContext.hasChanges else { return }
        try viewContext.save()
    }

    /// Saves and returns whether it worked, for call sites that have nothing to show (background
    /// transitions, scene teardown).
    @discardableResult
    func saveSilently() -> Bool {
        do {
            try save()
            return true
        } catch {
            print("ChoreStore: failed to save — \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Writing

    /// Creates a chore event for `choreType`, stamps it with `date`, and saves.
    ///
    /// - Throws: the save failure, so the caller can surface it instead of losing the entry.
    @discardableResult
    func logEvent(for choreType: ChoreType,
                  date: Date = Date(),
                  notes: String? = nil) throws -> ChoreEvent {
        let event = ChoreEvent(context: viewContext)
        event.choreType = choreType
        event.date = date as NSDate
        event.notes = Self.normalizedNotes(notes)
        try refreshMostRecent(for: choreType)
        try save()
        return event
    }

    /// Deletes an event and keeps its type's `mostRecent` in step.
    func delete(event: ChoreEvent) throws {
        let owner = event.choreType
        viewContext.delete(event)
        try save()
        if let owner {
            try refreshMostRecent(for: owner)
            try save()
        }
    }

    /// Re-derives a chore type's denormalized `mostRecent` from its events, so the value stays
    /// correct however an event was added or removed.
    func refreshMostRecent(for choreType: ChoreType) throws {
        choreType.mostRecent = try mostRecentEvent(for: choreType)?.date
    }

    /// Sets a type's `mostRecent` to nil when it has no logged events left.
    func clearMostRecentIfNeeded(for choreType: ChoreType) throws {
        if try mostRecentEvent(for: choreType) == nil {
            choreType.mostRecent = nil
            try save()
        }
    }

    // MARK: - First launch seeding

    /// Whether the store already holds chore types. A fetch failure is reported rather than
    /// answered as "no", which would seed a duplicate list over a store that merely could not be
    /// read.
    func hasChoreTypes() throws -> Bool {
        try fetch(ChoreType.fetchRequest()).isEmpty == false
    }

    /// The starting chore list for a brand-new store. Phase 2 moves this to user-owned data.
    func seedDefaultChoreTypes() throws {
        for name in Self.defaultChoreNames {
            let choreType = ChoreType(context: viewContext)
            choreType.name = name
        }
        try save()
    }

    static let defaultChoreNames = [
        "Vacuum", "Mop", "Kitchen", "Dishwasher", "Bathroom", "Laundry", "Groceries", "Misc.", "Dusting"
    ]

    /// Notes are stored trimmed, and an empty note is stored as nil rather than "".
    private static func normalizedNotes(_ notes: String?) -> String? {
        guard let notes else { return nil }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Error surfacing

extension UIViewController {

    /// Shows a store failure to the user. The old stack "handled" these with `fatalError`, which
    /// took the app down on a save conflict or an unmigratable store.
    func presentStoreError(_ error: Error) {
        let alert = UIAlertController(
            title: "Couldn't save your chores",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
