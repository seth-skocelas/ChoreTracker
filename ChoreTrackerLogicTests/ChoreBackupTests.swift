//
//  ChoreBackupTests.swift
//  ChoreTrackerLogicTests
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import XCTest
@testable import ChoreTracker

/// The backup file format: lossless round-trips, the guards that refuse foreign or
/// damaged files, and the deterministic ordering rules. These exercise the pure
/// layer (`ChoreBackupFile` + `ChoreBackup.encode/decode` + the order comparators)
/// without Core Data; the full export → wipe → import path over the live store is
/// proven on screen by the `--debug-backup-roundtrip` harness instead.
final class ChoreBackupTests: XCTestCase {

    /// A moment with sub-second precision — the whole point of the JSON number date
    /// encoding is that 14:03:27.481 comes back as 14:03:27.481.
    private let instant = Date(timeIntervalSinceReferenceDate: 788_123_456.789)

    private func sampleType(name: String? = "Vacuum",
                            interval: Int32 = 7,
                            sortIndex: Int32 = 0,
                            due: Date? = nil,
                            archived: Date? = nil,
                            mostRecent: Date? = nil) -> ChoreBackupType {
        ChoreBackupType(name: name, intervalDays: interval, sortIndex: sortIndex,
                        dueDate: due, archivedAt: archived, mostRecent: mostRecent)
    }

    private func sampleEvent(typeIndex: Int? = 0, date: Date? = nil, notes: String? = nil) -> ChoreBackupEvent {
        ChoreBackupEvent(typeIndex: typeIndex, date: date, notes: notes)
    }

    private func sampleFile() -> ChoreBackupFile {
        ChoreBackupFile(schemaVersion: ChoreBackupFile.currentSchemaVersion,
                        exportedAt: instant,
                        choreTypes: [sampleType(),
                                     sampleType(name: "Dishes", interval: 1, sortIndex: 1,
                                                due: instant, mostRecent: instant)],
                        choreEvents: [sampleEvent(date: instant, notes: "under the couch"),
                                      sampleEvent(typeIndex: 1, date: nil, notes: nil)])
    }

    // MARK: - Round-trip fidelity

    func testEveryFieldSurvivesTheRoundTrip() throws {
        let file = sampleFile()
        let decoded = try ChoreBackup.decode(try ChoreBackup.encode(file))
        XCTAssertEqual(decoded, file)
    }

    func testSubSecondDatesAreNotTruncated() throws {
        let file = ChoreBackupFile(schemaVersion: 1,
                                   exportedAt: instant,
                                   choreTypes: [],
                                   choreEvents: [sampleEvent(typeIndex: nil, date: instant)])
        let decoded = try ChoreBackup.decode(try ChoreBackup.encode(file))
        let roundTripped = try XCTUnwrap(decoded.choreEvents.first?.date)
        XCTAssertEqual(roundTripped.timeIntervalSinceReferenceDate,
                       instant.timeIntervalSinceReferenceDate,
                       accuracy: 1e-6,
                       "the JSON number date encoding must preserve sub-second precision")
    }

    func testNilFieldsStayNil() throws {
        let file = ChoreBackupFile(schemaVersion: 1,
                                   exportedAt: instant,
                                   choreTypes: [sampleType(name: nil, due: nil, archived: nil, mostRecent: nil)],
                                   choreEvents: [sampleEvent(typeIndex: nil, date: nil, notes: nil)])
        let decoded = try ChoreBackup.decode(try ChoreBackup.encode(file))
        let type = try XCTUnwrap(decoded.choreTypes.first)
        XCTAssertNil(type.name)
        XCTAssertNil(type.dueDate)
        XCTAssertNil(type.archivedAt)
        XCTAssertNil(type.mostRecent)
        let event = try XCTUnwrap(decoded.choreEvents.first)
        XCTAssertNil(event.typeIndex)
        XCTAssertNil(event.date)
        XCTAssertNil(event.notes)
    }

    func testEncodingIsDeterministic() throws {
        // Pretty-printed and key-sorted: the same file always produces the same bytes,
        // so two exports of one store diff cleanly.
        XCTAssertEqual(try ChoreBackup.encode(sampleFile()), try ChoreBackup.encode(sampleFile()))
    }

    // MARK: - Guards

    func testNewerSchemaVersionIsRefused() throws {
        var file = sampleFile()
        file.schemaVersion = ChoreBackupFile.currentSchemaVersion + 1
        XCTAssertThrowsError(try ChoreBackup.decode(try ChoreBackup.encode(file))) { error in
            guard case ChoreBackupError.unsupportedVersion(let version) = error else {
                return XCTFail("expected unsupportedVersion, got \(error)")
            }
            XCTAssertEqual(version, ChoreBackupFile.currentSchemaVersion + 1)
        }
    }

    func testEventPointingOutsideTheTypeListIsRefused() throws {
        var file = sampleFile()
        file.choreEvents[0].typeIndex = 99
        XCTAssertThrowsError(try ChoreBackup.decode(try ChoreBackup.encode(file))) { error in
            guard case ChoreBackupError.invalidStructure = error else {
                return XCTFail("expected invalidStructure, got \(error)")
            }
        }
    }

    func testForeignJsonIsRefusedAsUnreadable() {
        XCTAssertThrowsError(try ChoreBackup.decode(Data(#"{"hello":"world"}"#.utf8))) { error in
            guard case ChoreBackupError.unreadable = error else {
                return XCTFail("expected unreadable, got \(error)")
            }
        }
        XCTAssertThrowsError(try ChoreBackup.decode(Data("not json at all".utf8))) { error in
            guard case ChoreBackupError.unreadable = error else {
                return XCTFail("expected unreadable, got \(error)")
            }
        }
    }

    func testErrorMessagesAreActionable() {
        for error in [ChoreBackupError.unreadable,
                      ChoreBackupError.unsupportedVersion(2),
                      ChoreBackupError.invalidStructure("event 1 points at chore type 9")] {
            let message = error.errorDescription
            XCTAssertFalse(message?.isEmpty ?? true)
        }
    }

    // MARK: - Ordering rules

    func testTypesSortByManualIndexThenName() {
        let types = [sampleType(name: "Zed", sortIndex: 5),
                     sampleType(name: "Alpha", sortIndex: 5),
                     sampleType(name: "Earlier", sortIndex: 1)]
        let sorted = types.sorted(by: ChoreBackup.typeOrder)
        XCTAssertEqual(sorted.map { $0.name }, ["Earlier", "Alpha", "Zed"],
                       "sortIndex decides first; the name only breaks ties within one index")
    }

    func testEventsSortByDateWithUndatedLast() {
        let events = [sampleEvent(date: nil, notes: "zzz"),
                      sampleEvent(date: instant.addingTimeInterval(3_600), notes: "later"),
                      sampleEvent(date: nil, notes: "aaa"),
                      sampleEvent(date: instant, notes: "now")]
        let sorted = events.sorted(by: ChoreBackup.eventOrder)
        XCTAssertEqual(sorted.map { $0.notes }, ["now", "later", "aaa", "zzz"],
                       "dated events come first in date order; undated ones follow, ordered by notes")
    }
}