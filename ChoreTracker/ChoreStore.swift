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
    ///
    /// Every successful save resyncs the local notifications: the digest count and the
    /// per-type due reminders are derived from the store, so a Done, an edit, an archive, a
    /// reset, or an import all leave the pending set in step without any screen remembering
    /// to refresh them.
    func save() throws {
        guard viewContext.hasChanges else { return }
        try viewContext.save()
        ReminderScheduler.shared.sync()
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

    /// Creates or updates an event from editor input and saves. The store owns `mostRecent`
    /// maintenance: whichever types gain or lose an entry get re-derived here, so no screen has
    /// to remember to refresh anything.
    ///
    /// - Throws: the save failure, so the caller can surface it instead of losing the entry.
    @discardableResult
    func save(event existing: ChoreEvent?,
              type chosenType: ChoreType,
              date: Date,
              notes: String?) throws -> ChoreEvent {
        let event = existing ?? ChoreEvent(context: viewContext)
        let previousType = event.choreType
        event.choreType = chosenType
        event.date = date as NSDate
        event.notes = Self.normalizedNotes(notes)

        try refreshMostRecent(for: chosenType)
        // The type this event used to belong to may have just lost its most recent entry.
        if let previousType, previousType !== chosenType {
            try refreshMostRecent(for: previousType)
        }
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

    /// Everything needed to put a deleted event back: the store keeps no reference to the
    /// deleted object itself, so undo carries a plain snapshot instead.
    struct EventSnapshot {
        let choreType: ChoreType
        let date: Date?
        let notes: String?
    }

    /// Deletes an event and returns enough to recreate it, so the caller can offer undo.
    /// An event with no chore type cannot be recreated, so it deletes without a snapshot.
    func deleteWithSnapshot(event: ChoreEvent) throws -> EventSnapshot? {
        guard let choreType = event.choreType else {
            try delete(event: event)
            return nil
        }
        let snapshot = EventSnapshot(choreType: choreType,
                                     date: event.date as Date?,
                                     notes: event.notes)
        try delete(event: event)
        return snapshot
    }

    /// Recreates a deleted event from its snapshot (undo) and saves.
    @discardableResult
    func restore(snapshot: EventSnapshot) throws -> ChoreEvent {
        let event = ChoreEvent(context: viewContext)
        event.choreType = snapshot.choreType
        event.date = snapshot.date as NSDate?
        event.notes = snapshot.notes
        try refreshMostRecent(for: snapshot.choreType)
        try save()
        return event
    }

    /// Re-derives a chore type's denormalized `mostRecent` from its events, so the value stays
    /// correct however an event was added or removed.
    func refreshMostRecent(for choreType: ChoreType) throws {
        choreType.mostRecent = try mostRecentEvent(for: choreType)?.date
    }

    // MARK: - First launch seeding

    /// Whether the store already holds chore types. A fetch failure is reported rather than
    /// answered as "no", which would seed a duplicate list over a store that merely could not be
    /// read.
    func hasChoreTypes() throws -> Bool {
        try fetch(ChoreType.fetchRequest()).isEmpty == false
    }

    /// Whether the store has deliberately held data at least once — seeded, imported, or
    /// reset. First-launch seeding answers an empty store with the default list only until
    /// this is set: after a reset (or an import) an empty store is the user's choice, not a
    /// brand-new install.
    static let dataInitializedKey = "ChoreStore.dataInitialized"

    /// Whether first-launch seeding has already run for this store.
    var isDataInitialized: Bool {
        UserDefaults.standard.bool(forKey: Self.dataInitializedKey)
    }

    /// The starting chore list for a brand-new store: the classic defaults with sensible
    /// intervals. "Misc." deliberately ships without a schedule — it is the log-only catch-all.
    static let defaultChoreSeeds: [(name: String, intervalDays: Int32)] = [
        ("Vacuum", 7), ("Mop", 14), ("Kitchen", 3), ("Dishwasher", 3), ("Bathroom", 7),
        ("Laundry", 7), ("Groceries", 7), ("Misc.", 0), ("Dusting", 14),
    ]

    func seedDefaultChoreTypes() throws {
        for (index, seed) in Self.defaultChoreSeeds.enumerated() {
            let choreType = ChoreType(context: viewContext)
            choreType.name = seed.name
            choreType.intervalDays = seed.intervalDays
            choreType.sortIndex = Int32(index)
        }
        try save()
        // A fresh store seeds its own order, so the upgrade backfill below has nothing to do.
        UserDefaults.standard.set(true, forKey: Self.sortIndexAssignedKey)
        // The seed list is for a brand-new store only: mark the store as deliberately holding
        // data, so an emptied store later (a reset) is not answered with the defaults again.
        UserDefaults.standard.set(true, forKey: Self.dataInitializedKey)
    }

    // MARK: - Reset

    /// Empties the store: every logged event — including the type-less legacy entries — and
    /// every chore type, in one save. Sets the data-initialized flag so the first-launch
    /// seeding does not answer the now-empty store with the default list on the next launch:
    /// the seed list is for a brand-new store only.
    ///
    /// Deliberately offers no undo: the confirmation says up front that the reset cannot be
    /// undone, and the event-level snapshot machinery is per-event, not store-wide.
    func resetAllData() throws {
        do {
            for event in try fetch(ChoreEvent.fetchRequest()) {
                viewContext.delete(event)
            }
            for choreType in try fetch(ChoreType.fetchRequest()) {
                viewContext.delete(choreType)
            }
            try save()
            UserDefaults.standard.set(true, forKey: Self.dataInitializedKey)
        } catch {
            viewContext.rollback()
            throw error
        }
    }

    // MARK: - Phase 2: the chore list itself is user data

    /// Internal (not private) because `ChoreBackup.swift`'s store extension marks the
    /// order as explicitly assigned after an import.
    static let sortIndexAssignedKey = "ChoreStore.sortIndicesAssigned"

    /// Gives every chore type a manual-order position. Stores written before `sortIndex` existed
    /// get one here, alphabetically — the order the list has always shown; ties fall back to the
    /// name. Runs once per install; a fresh store seeds its own indices.
    func assignSortIndicesIfNeeded() throws {
        guard !UserDefaults.standard.bool(forKey: Self.sortIndexAssignedKey) else { return }
        let request: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        let choreTypes = try fetch(request)
        for (index, choreType) in choreTypes.enumerated() {
            choreType.sortIndex = Int32(index)
        }
        try save()
        UserDefaults.standard.set(true, forKey: Self.sortIndexAssignedKey)
    }

    /// Active chore types — not archived — in the user's manual order, then by name.
    func activeChoreTypes() throws -> [ChoreType] {
        let request: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        request.predicate = NSPredicate(format: "archivedAt == nil")
        request.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true),
                                   NSSortDescriptor(key: "name", ascending: true)]
        return try fetch(request)
    }

    /// Archived chore types, by name. They leave the home list but keep their log history.
    func archivedChoreTypes() throws -> [ChoreType] {
        let request: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        request.predicate = NSPredicate(format: "archivedAt != nil")
        request.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]
        return try fetch(request)
    }

    /// Adds a chore type at the end of the manual order.
    @discardableResult
    func createChoreType(name rawName: String) throws -> ChoreType {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextIndex = Int32(try activeChoreTypes().count)
        let choreType = ChoreType(context: viewContext)
        choreType.name = name.isEmpty ? "Untitled chore" : name
        choreType.sortIndex = nextIndex
        try save()
        return choreType
    }

    /// Renames a chore type. An empty name is ignored rather than blanking the row.
    func renameChoreType(_ choreType: ChoreType, to rawName: String) throws {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        choreType.name = name
        try save()
    }

    /// Sets the "every N days" schedule. 0 clears it — and any explicit due date, which would
    /// otherwise keep overriding the new schedule — so the chore stops being due until a new
    /// schedule is set.
    func setSchedule(for choreType: ChoreType, intervalDays: Int32?) throws {
        let interval = max(0, intervalDays ?? 0)
        choreType.intervalDays = interval
        if interval == 0 {
            choreType.dueDate = nil
        }
        try save()
    }

    /// Hides a chore type from the home list without touching its log history.
    func archiveChoreType(_ choreType: ChoreType) throws {
        choreType.archivedAt = Date()
        try save()
    }

    /// Brings an archived chore type back to the home list.
    func unarchiveChoreType(_ choreType: ChoreType) throws {
        choreType.archivedAt = nil
        try save()
    }

    /// Deletes a chore type and its logged events. The relationship nullifies rather than
    /// cascades, so the events are deleted explicitly instead of being left orphaned in the store.
    func deleteChoreType(_ choreType: ChoreType) throws {
        let request: NSFetchRequest<ChoreEvent> = ChoreEvent.fetchRequest()
        request.predicate = NSPredicate(format: "choreType = %@", choreType)
        for event in try fetch(request) {
            viewContext.delete(event)
        }
        viewContext.delete(choreType)
        try save()
    }

    /// Persists a new manual order: `sortIndex` becomes each type's position, so the order
    /// survives relaunch and matches what Manage chores shows.
    func reorderChoreTypes(_ orderedTypes: [ChoreType]) throws {
        for (index, choreType) in orderedTypes.enumerated() {
            choreType.sortIndex = Int32(index)
        }
        try save()
    }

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
    ///
    /// - Parameter title: what went wrong, e.g. the backup feature's "Couldn't export your
    ///   backup"; the default suits ordinary save failures.
    func presentStoreError(_ error: Error, title: String = "Couldn't save your chores") {
        let alert = UIAlertController(
            title: title,
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
