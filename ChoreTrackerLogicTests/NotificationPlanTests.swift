//
//  NotificationPlanTests.swift
//  ChoreTrackerLogicTests
//
//  Created by Hermes Agent on 12/13/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import XCTest
@testable import ChoreTracker

/// The pure scheduling decisions behind Phase 9's local notifications — digest text and
/// gating, per-type reminder text and fire date, identifiers, and the default times. No
/// `UNUserNotificationCenter`, no store: the same fixed calendar and moment as the status
/// calculator's tests, so nothing depends on the machine's time zone.
final class NotificationPlanTests: XCTestCase {

    private var calendar: Calendar = .current
    private var now: Date = Date()

    override func setUp() {
        super.setUp()
        var fixed = Calendar(identifier: .gregorian)
        fixed.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar = fixed
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 12))!
    }

    private func days(_ count: Int) -> Date {
        calendar.date(byAdding: .day, value: count, to: now)!
    }

    private func hours(_ count: Int) -> Date {
        calendar.date(byAdding: .hour, value: count, to: now)!
    }

    // MARK: - Digest content and gating

    func testDigestMessagePluralizes() {
        XCTAssertEqual(ReminderPlan.digestMessage(overdueCount: 1), "1 chore is overdue")
        XCTAssertEqual(ReminderPlan.digestMessage(overdueCount: 2), "2 chores are overdue")
        XCTAssertEqual(ReminderPlan.digestMessage(overdueCount: 12), "12 chores are overdue")
    }

    func testDigestMessageIsNilWhenNothingIsOverdue() {
        XCTAssertNil(ReminderPlan.digestMessage(overdueCount: 0))
        XCTAssertNil(ReminderPlan.digestMessage(overdueCount: -1))
    }

    func testDigestSchedulesOnlyWhenEnabledAndSomethingIsOverdue() {
        XCTAssertTrue(ReminderPlan.shouldScheduleDigest(enabled: true, overdueCount: 3))
        XCTAssertFalse(ReminderPlan.shouldScheduleDigest(enabled: true, overdueCount: 0),
                       "an empty digest says nothing; nothing is scheduled")
        XCTAssertFalse(ReminderPlan.shouldScheduleDigest(enabled: false, overdueCount: 3),
                       "opted out means no digest, however many chores are overdue")
    }

    // MARK: - Per-type reminder content and timing

    func testReminderMessageNamesTheChore() {
        XCTAssertEqual(ReminderPlan.reminderMessage(choreName: "Vacuum"), "Vacuum is due today")
    }

    func testReminderFiresTodayAtTheChosenTimeWhenItIsStillAhead() {
        let dueToday = now // same calendar day
        let fire = ReminderPlan.reminderFireDate(dueDate: dueToday, hour: 14, minute: 30,
                                                 now: now, calendar: calendar)
        XCTAssertNotNil(fire)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire!)
        XCTAssertEqual(components.day, 13)
        XCTAssertEqual(components.hour, 14)
        XCTAssertEqual(components.minute, 30)
        XCTAssertGreaterThan(fire!, now)
    }

    func testReminderSkippedWhenTheTimeHasAlreadyPassed() {
        // Now is 12:00; a 9:00 reminder today is in the past.
        XCTAssertNil(ReminderPlan.reminderFireDate(dueDate: now, hour: 9, minute: 0,
                                                   now: now, calendar: calendar))
    }

    func testReminderSkippedWhenTheDueDateIsNotToday() {
        XCTAssertNil(ReminderPlan.reminderFireDate(dueDate: days(1), hour: 9, minute: 0,
                                                   now: now, calendar: calendar),
                     "a chore due tomorrow is not due yet")
        XCTAssertNil(ReminderPlan.reminderFireDate(dueDate: days(-1), hour: 9, minute: 0,
                                                   now: now, calendar: calendar),
                     "an overdue chore belongs to the digest, not a per-type reminder")
    }

    func testReminderSkippedWithoutADueDate() {
        XCTAssertNil(ReminderPlan.reminderFireDate(dueDate: nil, hour: 9, minute: 0,
                                                   now: now, calendar: calendar))
    }

    func testReminderFiresAtTheDueDatesOwnDayBoundary() {
        // A due date late tonight still fires at today's chosen hour when that hour is ahead.
        let lateTonight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13,
                                                             hour: 23, minute: 45))!
        let fire = ReminderPlan.reminderFireDate(dueDate: lateTonight, hour: 13, minute: 0,
                                                 now: now, calendar: calendar)
        XCTAssertNotNil(fire)
        XCTAssertEqual(calendar.dateComponents([.hour], from: fire!).hour, 13)
    }

    // MARK: - Identifiers and defaults

    func testDigestIdentifierIsStable() {
        XCTAssertEqual(ReminderPlan.digestIdentifier, "com.SJS.ChoreTracker.reminders.digest")
    }

    func testPerTypeIdentifiersDifferByChore() {
        let vacuum = ReminderPlan.perTypeIdentifier(choreName: "Vacuum")
        let mop = ReminderPlan.perTypeIdentifier(choreName: "Mop")
        XCTAssertNotEqual(vacuum, mop)
        XCTAssertTrue(vacuum.contains("Vacuum"))
        XCTAssertTrue(mop.contains("Mop"))
    }

    func testDefaultTimesAreSane() {
        // The sane default is 9:00 AM for both times — inside a valid hour/minute range.
        XCTAssertEqual(ReminderPlan.defaultDigestHour, 9)
        XCTAssertEqual(ReminderPlan.defaultDigestMinute, 0)
        XCTAssertEqual(ReminderPlan.defaultReminderHour, 9)
        XCTAssertEqual(ReminderPlan.defaultReminderMinute, 0)
        XCTAssertLessThan(ReminderPlan.defaultDigestHour, 24)
        XCTAssertLessThan(ReminderPlan.defaultReminderMinute, 60)
    }
}