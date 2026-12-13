//
//  ChoreCSV.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/13/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import Foundation

/// The human-readable companion to the JSON backup: two CSV documents — every chore type
/// and every logged event — that open cleanly in a spreadsheet.
///
/// Deliberately lossy and deliberately *not* importable: the JSON file stays the restore
/// path (schema-versioned, exact dates, archived state preserved). CSV is for reading the
/// store — sharing a log with someone non-technical, eyeballing the history. Anything that
/// needs to round-trip goes through the JSON backup.
enum ChoreCSV {

    /// The types document's header — the columns the plan documents, in order.
    static let typesHeader = "Name,Interval Days,Archived"

    /// The events document's header — the columns the plan documents, in order.
    static let eventsHeader = "Date,Chore,Notes"

    /// One chore type as a CSV row. Plain data so the logic tests can exercise the
    /// renderer without Core Data — the same split `ChoreBackupType` exists for.
    struct TypeRow {
        var name: String?
        var intervalDays: Int32
        var archived: Bool
    }

    /// One logged event as a CSV row. `choreName` resolves straight off the relationship
    /// at export time — no index round-trip — so legacy type-less events carry nil and
    /// render an empty field rather than being dropped or fabricated.
    struct EventRow {
        var date: Date?
        var choreName: String?
        var notes: String?
    }

    /// Renders the types document: header, then one row per chore. `Interval Days` is the
    /// stored value — 0 means "no schedule" — and `Archived` is Yes/No.
    static func typesCSV(_ rows: [TypeRow]) -> String {
        var lines = [typesHeader]
        for row in rows {
            lines.append([csvField(row.name ?? ""),
                          String(row.intervalDays),
                          row.archived ? "Yes" : "No"].joined(separator: ","))
        }
        return document(lines)
    }

    /// Renders the events document: header, then one row per event. Dates ride as ISO 8601
    /// local time (`yyyy-MM-dd'T'HH:mm:ss`); an undated event's date field stays empty.
    static func eventsCSV(_ rows: [EventRow], calendar: Calendar = .current) -> String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.calendar = calendar
        stamp.timeZone = calendar.timeZone
        stamp.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        var lines = [eventsHeader]
        for row in rows {
            lines.append([row.date.map { stamp.string(from: $0) } ?? "",
                          csvField(row.choreName ?? ""),
                          csvField(row.notes ?? "")].joined(separator: ","))
        }
        return document(lines)
    }

    /// One record per line, header first, trailing newline — spreadsheet-friendly.
    private static func document(_ lines: [String]) -> String {
        lines.joined(separator: "\n") + "\n"
    }

    /// Quotes a field only when it needs it — a comma, quote, or line break inside — and
    /// doubles any embedded quotes. The RFC 4180 rule.
    static func csvField(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"")
            || value.contains("\n") || value.contains("\r") else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Writes both documents to day-stamped files the share sheet can hand to the Files
    /// app — the same stamp convention the JSON export uses. Returns the URLs to share,
    /// types first.
    static func writeExportFiles(types: String, events: String, date: Date = Date()) throws -> [URL] {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd"
        let day = stamp.string(from: date)
        return [
            try write(types, fileName: "ChoreTracker-Types-\(day).csv"),
            try write(events, fileName: "ChoreTracker-Events-\(day).csv"),
        ]
    }

    private static func write(_ csv: String, fileName: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        // A String's UTF-8 representation cannot fail.
        try csv.data(using: .utf8)!.write(to: url, options: [.atomic])
        return url
    }
}

// MARK: - Store integration

extension ChoreStore {

    /// Renders the two CSV documents from the store's contents — every chore type (archived
    /// included) and every logged event — and writes them as files the share sheet can hand
    /// off. Returns the URLs to share, types first.
    ///
    /// The rows ride the JSON backup's comparators (`ChoreBackup.typeOrder` / `eventOrder`)
    /// so both documents describe the store the same way: types in manual order then name,
    /// events in date order with undated last. Each row's fields resolve straight off the
    /// managed objects — an event's type name comes off its relationship, never through an
    /// index — so the lossy companion can't misattribute an entry.
    func exportCSVFiles(now: Date = Date()) throws -> [URL] {
        let choreTypes = try fetch(ChoreType.fetchRequest())
        let events = try fetch(ChoreEvent.fetchRequest())

        let typeRows = choreTypes
            .map { ($0, ChoreBackupType(name: $0.name,
                                        intervalDays: $0.intervalDays,
                                        sortIndex: $0.sortIndex,
                                        dueDate: nil,
                                        archivedAt: $0.archivedAt,
                                        mostRecent: nil)) }
            .sorted { ChoreBackup.typeOrder($0.1, $1.1) }
            .map { ChoreCSV.TypeRow(name: $0.0.name,
                                    intervalDays: $0.0.intervalDays,
                                    archived: $0.0.archivedAt != nil) }

        let eventRows = events
            .map { ($0, ChoreBackupEvent(typeIndex: nil,
                                         date: $0.date as Date?,
                                         notes: $0.notes)) }
            .sorted { ChoreBackup.eventOrder($0.1, $1.1) }
            .map { ChoreCSV.EventRow(date: $0.1.date,
                                     choreName: $0.0.choreType?.name,
                                     notes: $0.0.notes) }

        return try ChoreCSV.writeExportFiles(types: ChoreCSV.typesCSV(typeRows),
                                             events: ChoreCSV.eventsCSV(eventRows),
                                             date: now)
    }
}