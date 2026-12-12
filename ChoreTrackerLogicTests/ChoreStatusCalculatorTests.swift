//
//  ChoreStatusCalculatorTests.swift
//  ChoreTrackerLogicTests
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import XCTest
@testable import ChoreTracker

/// The due-date math behind the home list's chips and sections. These exercise the
/// pure `ChoreStatusCalculator` overloads — no Core Data, no store — against a fixed
/// calendar and moment so the results never depend on the machine's time zone.
final class ChoreStatusCalculatorTests: XCTestCase {

    private var calendar: Calendar = .current
    private var now: Date = Date()

    override func setUp() {
        super.setUp()
        var fixed = Calendar(identifier: .gregorian)
        fixed.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar = fixed
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12))!
    }

    private func days(_ count: Int) -> Date {
        calendar.date(byAdding: .day, value: count, to: now)!
    }

    // MARK: - nextDueDate

    func testExplicitDueDateWinsOverTheInterval() {
        let due = days(3)
        let next = ChoreStatusCalculator.nextDueDate(intervalDays: 7,
                                                     dueDate: due,
                                                     mostRecent: days(-2),
                                                     calendar: calendar)
        XCTAssertEqual(next, due, "an explicit due date must win over most-recent-plus-interval")
    }

    func testIntervalRunsFromTheMostRecentLog() {
        let next = ChoreStatusCalculator.nextDueDate(intervalDays: 7,
                                                     dueDate: nil,
                                                     mostRecent: days(-2),
                                                     calendar: calendar)
        XCTAssertEqual(next, days(5))
    }

    func testNoScheduleWithoutAnythingToComputeFrom() {
        XCTAssertNil(ChoreStatusCalculator.nextDueDate(intervalDays: 7, dueDate: nil, mostRecent: nil, calendar: calendar))
        XCTAssertNil(ChoreStatusCalculator.nextDueDate(intervalDays: 0, dueDate: nil, mostRecent: now, calendar: calendar),
                     "an interval of 0 means 'no schedule', not 'due every zero days'")
    }

    // MARK: - status

    func testPastDueDateIsOverdueByWholeDays() {
        let status = ChoreStatusCalculator.status(intervalDays: 0, dueDate: days(-3), mostRecent: nil,
                                                 now: now, calendar: calendar)
        XCTAssertEqual(status.dueStatus, .overdue(days: 3))
        XCTAssertEqual(status.chipText, "Overdue 3d")
        XCTAssertEqual(status.section, .overdue)
        XCTAssertEqual(status.dueDate, days(-3))
    }

    func testDueEarlierTodayStillCountsAsDueToday() {
        // The math is whole calendar days, so a due date at 00:05 today read at noon is
        // "due today", not overdue — the chip must not flip mid-conversation.
        let dueToday = calendar.date(bySettingHour: 0, minute: 5, second: 0, of: now)!
        let status = ChoreStatusCalculator.status(intervalDays: 0, dueDate: dueToday, mostRecent: nil,
                                                 now: now, calendar: calendar)
        XCTAssertEqual(status.dueStatus, .dueToday)
        XCTAssertEqual(status.chipText, "Due Today")
        XCTAssertEqual(status.section, .dueToday)
    }

    func testFutureDueDateIsUpcoming() {
        let status = ChoreStatusCalculator.status(intervalDays: 0, dueDate: days(4), mostRecent: nil,
                                                 now: now, calendar: calendar)
        XCTAssertEqual(status.dueStatus, .upcoming(days: 4))
        XCTAssertEqual(status.chipText, "Due in 4d")
        XCTAssertEqual(status.section, .upcoming)
    }

    func testUnloggedUnscheduledChoreIsNeverLogged() {
        let status = ChoreStatusCalculator.status(intervalDays: 0, dueDate: nil, mostRecent: nil,
                                                 now: now, calendar: calendar)
        XCTAssertEqual(status.dueStatus, .neverLogged)
        XCTAssertNil(status.chipText, "a chore with no schedule shows no chip")
        XCTAssertEqual(status.section, .neverLogged)
    }

    func testLoggedUnscheduledChoreIsNoSchedule() {
        let status = ChoreStatusCalculator.status(intervalDays: 0, dueDate: nil, mostRecent: days(-5),
                                                 now: now, calendar: calendar)
        XCTAssertEqual(status.dueStatus, .noSchedule)
        XCTAssertNil(status.chipText)
        XCTAssertEqual(status.section, .noSchedule)
    }

    func testIntervalScheduleDrivesTheStatusFromTheLastLog() {
        // Logged 2 days ago on a 7-day schedule: due in 5 days.
        let status = ChoreStatusCalculator.status(intervalDays: 7, dueDate: nil, mostRecent: days(-2),
                                                 now: now, calendar: calendar)
        XCTAssertEqual(status.dueStatus, .upcoming(days: 5))
    }

    // MARK: - VoiceOver phrases

    func testVoiceOverPhrases() {
        XCTAssertEqual(ChoreDueStatus.overdue(days: 1).voiceOverPhrase, "overdue by 1 day")
        XCTAssertEqual(ChoreDueStatus.overdue(days: 3).voiceOverPhrase, "overdue by 3 days")
        XCTAssertEqual(ChoreDueStatus.dueToday.voiceOverPhrase, "due today")
        XCTAssertEqual(ChoreDueStatus.upcoming(days: 1).voiceOverPhrase, "due in 1 day")
        XCTAssertEqual(ChoreDueStatus.upcoming(days: 5).voiceOverPhrase, "due in 5 days")
        XCTAssertEqual(ChoreDueStatus.neverLogged.voiceOverPhrase, "never logged")
        XCTAssertEqual(ChoreDueStatus.noSchedule.voiceOverPhrase, "no schedule")
    }

    func testSectionTitles() {
        XCTAssertEqual(ChoreSection.overdue.title, "Overdue")
        XCTAssertEqual(ChoreSection.dueToday.title, "Due Today")
        XCTAssertEqual(ChoreSection.upcoming.title, "Upcoming")
        XCTAssertEqual(ChoreSection.neverLogged.title, "Never Logged")
        XCTAssertEqual(ChoreSection.noSchedule.title, "No Schedule")
    }
}