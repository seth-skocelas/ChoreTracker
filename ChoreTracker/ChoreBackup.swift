//
//  ChoreBackup.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import Foundation

/// The on-disk shape of a backup file: every field of both entities, so an
/// export → import cycle is lossless.
///
/// Schema-versioned on purpose. `schemaVersion` lets a future format change be
/// detected instead of misread: a file from a newer app version is refused with a
/// clear message rather than half-imported.
///
/// Dates ride as JSON numbers (seconds since Apple's reference date) because
/// `JSONEncoder`/`JSONDecoder`'s default date strategy is `.deferredToDate`, which
/// round-trips a `Double` exactly — an event logged at 14:03:27.481 comes back at
/// the same instant, not truncated to the second the way an ISO string would be.
struct ChoreBackupFile: Codable, Equatable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var exportedAt: Date
    var choreTypes: [ChoreBackupType]
    var choreEvents: [ChoreBackupEvent]
}

/// One chore type as it appears in a backup file.
struct ChoreBackupType: Codable, Equatable {
    var name: String?
    var intervalDays: Int32
    var sortIndex: Int32
    var dueDate: Date?
    var archivedAt: Date?
    /// Exported for losslessness. The store re-derives it from the events on import,
    /// because the store — not the file — owns `mostRecent`.
    var mostRecent: Date?
}

/// One logged event as it appears in a backup file.
struct ChoreBackupEvent: Codable, Equatable {
    /// Index into the file's `choreTypes` array — a stable link that survives two
    /// chore types sharing a name. Nil for the legacy events that lost their type
    /// (the pre-Phase-0 bug fabricated them); those import back type-less rather
    /// than being silently dropped.
    var typeIndex: Int?
    var date: Date?
    var notes: String?
}

/// Why a backup file could not be read or applied. Every case carries a message a
/// user can act on.
enum ChoreBackupError: LocalizedError {
    case unreadable
    case unsupportedVersion(Int)
    case invalidStructure(String)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "That file isn't a ChoreTracker backup."
        case .unsupportedVersion(let version):
            return "This backup was made with a newer version of the app (schema \(version)). Update the app, or export a fresh backup from it."
        case .invalidStructure(let detail):
            return "This backup file is damaged: \(detail)."
        }
    }
}

/// Encoding, decoding, and the export file — the data half of the backup feature.
/// The store half (`exportBackupData` / `importBackupData`) lives in the
/// `ChoreStore` extension at the bottom of this file.
enum ChoreBackup {

    /// Encodes the given chore types and events as backup JSON. Types are written
    /// in the user's manual order (then by name) and events in date order, so the
    /// same store always produces the same file — easy to diff, easy to test.
    static func data(types: [ChoreType], events: [ChoreEvent], now: Date = Date()) throws -> Data {
        // Keep each row paired with its object so event links can be resolved against
        // the *ordered* list by identity — two chore types sharing a name cannot
        // borrow each other's index.
        let pairs = types.map { type in
            (type, ChoreBackupType(name: type.name,
                                   intervalDays: type.intervalDays,
                                   sortIndex: type.sortIndex,
                                   dueDate: type.dueDate,
                                   archivedAt: type.archivedAt,
                                   mostRecent: type.mostRecent as Date?))
        }
        let ordered = pairs.sorted { typeOrder($0.1, $1.1) }
        let indexByID = Dictionary(uniqueKeysWithValues: ordered.enumerated().map { ($0.element.0, $0.offset) })

        let file = ChoreBackupFile(
            schemaVersion: ChoreBackupFile.currentSchemaVersion,
            exportedAt: now,
            choreTypes: ordered.map { $0.1 },
            choreEvents: events.map { event in
                ChoreBackupEvent(typeIndex: event.choreType.flatMap { indexByID[$0] },
                                 date: event.date as Date?,
                                 notes: event.notes)
            }.sorted(by: eventOrder)
        )

        return try encode(file)
    }

    /// The manual order: `sortIndex` first, then name — the same rule the home list and the
    /// manage sheet sort by. Internal so the logic tests can exercise it without Core Data.
    static func typeOrder(_ lhs: ChoreBackupType, _ rhs: ChoreBackupType) -> Bool {
        lhs.sortIndex == rhs.sortIndex
            ? (lhs.name ?? "") < (rhs.name ?? "")
            : lhs.sortIndex < rhs.sortIndex
    }

    /// Date order with undated events last, then notes — deterministic so the same store
    /// always produces the same file.
    static func eventOrder(_ lhs: ChoreBackupEvent, _ rhs: ChoreBackupEvent) -> Bool {
        switch (lhs.date, rhs.date) {
        case let (left?, right?): return left < right
        case (nil, .some): return false
        case (.some, nil): return true
        case (nil, nil): return (lhs.notes ?? "") < (rhs.notes ?? "")
        }
    }

    /// The JSON encoding every backup file uses. Pretty-printed and key-sorted so two
    /// exports of the same store are byte-identical.
    static func encode(_ file: ChoreBackupFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    /// Decodes and validates backup JSON: the schema version must be one this app
    /// understands, and every event's type link must point into the file's type
    /// list. Validation happens before anything touches a store, so a damaged or
    /// foreign file is refused without side effects.
    static func decode(_ data: Data) throws -> ChoreBackupFile {
        let file: ChoreBackupFile
        do {
            file = try JSONDecoder().decode(ChoreBackupFile.self, from: data)
        } catch {
            throw ChoreBackupError.unreadable
        }

        guard file.schemaVersion <= ChoreBackupFile.currentSchemaVersion else {
            throw ChoreBackupError.unsupportedVersion(file.schemaVersion)
        }
        for (index, event) in file.choreEvents.enumerated() {
            if let typeIndex = event.typeIndex,
               !file.choreTypes.indices.contains(typeIndex) {
                throw ChoreBackupError.invalidStructure(
                    "event \(index + 1) points at chore type \(typeIndex), but the file holds \(file.choreTypes.count)")
            }
        }
        return file
    }

    /// Writes the export to a uniquely named file the share sheet can hand to the
    /// Files app. Returns the URL to share.
    static func writeExportFile(_ data: Data, date: Date = Date()) throws -> URL {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        let name = "ChoreTracker-Backup-\(stamp.string(from: date)).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: [.atomic])
        return url
    }
}

// MARK: - Store integration

extension ChoreStore {

    /// Encodes everything in the store — chore types (archived included) and every
    /// event — as backup JSON.
    func exportBackupData(now: Date = Date()) throws -> Data {
        let types = try fetch(ChoreType.fetchRequest())
        let events = try fetch(ChoreEvent.fetchRequest())
        return try ChoreBackup.data(types: types, events: events, now: now)
    }

    /// Replaces all chore data with a backup file and returns what was restored.
    ///
    /// The file is decoded and validated in full before the store is touched; the
    /// wipe-and-recreate then runs as one save, and any failure rolls the context
    /// back — a bad import can never leave the store half-wiped. `mostRecent` is
    /// re-derived from the imported events afterwards, because the store owns that
    /// value even though the file also carries it.
    func importBackupData(_ data: Data) throws -> (typeCount: Int, eventCount: Int) {
        let file = try ChoreBackup.decode(data)

        do {
            for event in try fetch(ChoreEvent.fetchRequest()) {
                viewContext.delete(event)
            }
            for choreType in try fetch(ChoreType.fetchRequest()) {
                viewContext.delete(choreType)
            }

            var restoredTypes: [ChoreType] = []
            for backupType in file.choreTypes {
                let choreType = ChoreType(context: viewContext)
                choreType.name = backupType.name
                choreType.intervalDays = backupType.intervalDays
                choreType.sortIndex = backupType.sortIndex
                choreType.dueDate = backupType.dueDate
                choreType.archivedAt = backupType.archivedAt
                choreType.mostRecent = backupType.mostRecent as NSDate?
                restoredTypes.append(choreType)
            }

            for backupEvent in file.choreEvents {
                let event = ChoreEvent(context: viewContext)
                if let typeIndex = backupEvent.typeIndex, restoredTypes.indices.contains(typeIndex) {
                    event.choreType = restoredTypes[typeIndex]
                }
                event.date = backupEvent.date as NSDate?
                event.notes = backupEvent.notes
            }

            // The store owns `mostRecent`: re-derive it from the imported events so
            // a hand-edited file can't leave the denormalized value lying.
            for choreType in restoredTypes {
                try refreshMostRecent(for: choreType)
            }

            try save()

            // The imported types carry their own manual order, so the first-launch
            // backfill must not re-sort them alphabetically afterwards.
            UserDefaults.standard.set(true, forKey: Self.sortIndexAssignedKey)
            // An import is deliberate data: the store is not brand-new, so first-launch
            // seeding must not answer it — even an empty backup — with the default list.
            UserDefaults.standard.set(true, forKey: Self.dataInitializedKey)

            return (restoredTypes.count, file.choreEvents.count)
        } catch {
            viewContext.rollback()
            throw error
        }
    }
}