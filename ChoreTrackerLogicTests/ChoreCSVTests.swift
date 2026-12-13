//
//  ChoreCSVTests.swift
//  ChoreTrackerLogicTests
//
//  Created by Hermes Agent on 12/13/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import XCTest
@testable import ChoreTracker

/// Phase 7: the CSV companion's renderer — headers, field rules, escaping — exercised on
/// the plain row structs without Core Data, the same split `ChoreBackupTests` uses. The
/// store half (`exportCSVFiles`) is covered end to end by the UI suite's Manage-sheet test.
final class ChoreCSVTests: XCTestCase {

    // MARK: - Headers

    /// The acceptance criterion: the headers match the columns the plan documents.
    func testTypesHeaderMatchesDocumentedColumns() {
        XCTAssertEqual(ChoreCSV.typesHeader, "Name,Interval Days,Archived")
        let csv = ChoreCSV.typesCSV([ChoreCSV.TypeRow(name: "Vacuum", intervalDays: 7, archived: false)])
        XCTAssertEqual(csv, "Name,Interval Days,Archived\nVacuum,7,No\n")
    }

    func testEventsHeaderMatchesDocumentedColumns() {
        XCTAssertEqual(ChoreCSV.eventsHeader, "Date,Chore,Notes")
        let csv = ChoreCSV.eventsCSV([ChoreCSV.EventRow(date: nil, choreName: "Kitchen", notes: nil)])
        XCTAssertTrue(csv.hasPrefix("Date,Chore,Notes\n"))
    }

    // MARK: - Types document

    func testArchivedFlagAndNoSchedule() {
        let csv = ChoreCSV.typesCSV([
            ChoreCSV.TypeRow(name: "Mop", intervalDays: 14, archived: true),
            ChoreCSV.TypeRow(name: "Misc.", intervalDays: 0, archived: false),
        ])
        XCTAssertTrue(csv.contains("Mop,14,Yes"), csv)
        // 0 is the stored "no schedule" value, rendered as-is.
        XCTAssertTrue(csv.contains("Misc.,0,No"), csv)
    }

    func testNilNameRendersEmptyField() {
        let csv = ChoreCSV.typesCSV([ChoreCSV.TypeRow(name: nil, intervalDays: 3, archived: false)])
        XCTAssertEqual(csv, "Name,Interval Days,Archived\n,3,No\n")
    }

    // MARK: - Events document

    func testEventDateRidesAsISO8601LocalTime() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT")!
        guard let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12,
                                                            hour: 14, minute: 3, second: 27)) else {
            return XCTFail("could not build the fixture date")
        }
        let csv = ChoreCSV.eventsCSV([ChoreCSV.EventRow(date: date, choreName: "Kitchen", notes: nil)],
                                     calendar: calendar)
        XCTAssertTrue(csv.contains("2026-12-12T14:03:27,Kitchen,"), csv)
    }

    func testUndatedEventKeepsEmptyDateField() {
        let csv = ChoreCSV.eventsCSV([ChoreCSV.EventRow(date: nil, choreName: "Bath", notes: "scrubbed")])
        // The row starts with the empty date field, then the chore — nothing fabricated.
        XCTAssertTrue(csv.hasPrefix("Date,Chore,Notes\n,Bath,scrubbed\n"), csv)
    }

    func testTypelessEventRendersEmptyChoreField() {
        let csv = ChoreCSV.eventsCSV([ChoreCSV.EventRow(date: nil, choreName: nil, notes: nil)])
        XCTAssertEqual(csv, "Date,Chore,Notes\n,,\n")
    }

    // MARK: - Escaping

    func testFieldQuotingFollowsRFC4180() {
        XCTAssertEqual(ChoreCSV.csvField("plain"), "plain")
        XCTAssertEqual(ChoreCSV.csvField("a,b"), "\"a,b\"")
        XCTAssertEqual(ChoreCSV.csvField("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(ChoreCSV.csvField("line1\nline2"), "\"line1\nline2\"")
        XCTAssertEqual(ChoreCSV.csvField("line1\rline2"), "\"line1\rline2\"")
    }

    func testNotesWithCommaOrQuoteRenderQuoted() {
        let csv = ChoreCSV.eventsCSV([ChoreCSV.EventRow(date: nil, choreName: "Bath", notes: "scrubbed, really")])
        XCTAssertTrue(csv.contains("Bath,\"scrubbed, really\""), csv)

        let quoted = ChoreCSV.eventsCSV([ChoreCSV.EventRow(date: nil, choreName: nil, notes: "said \"done\"")])
        XCTAssertTrue(quoted.contains("\"said \"\"done\"\"\""), quoted)
    }

    // MARK: - Document shape

    func testDocumentsEndWithExactlyOneNewline() {
        let types = ChoreCSV.typesCSV([])
        let events = ChoreCSV.eventsCSV([])
        // Header-only documents still end with a newline, and never double it.
        XCTAssertEqual(types, "Name,Interval Days,Archived\n")
        XCTAssertEqual(events, "Date,Chore,Notes\n")
    }
}