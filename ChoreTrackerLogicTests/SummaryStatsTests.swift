//
//  SummaryStatsTests.swift
//  ChoreTrackerLogicTests
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import XCTest
@testable import ChoreTracker

/// The summary screen's math: streaks and the reporting windows. These exercise the
/// pure entry points — `SummaryStats.streaks` and `SummaryPeriod.dateInterval` — against
/// a fixed calendar so nothing depends on the machine's time zone or today's date.
///
/// `SummaryStats.summary(for:choreTypes:events:)` itself takes live Core Data objects;
/// its rules are covered end-to-end by the Phase 4 UI test and the debug screens instead
/// of being rebuilt here on stand-in data.
final class SummaryStatsTests: XCTestCase {

    private var calendar: Calendar = .current
    private var now: Date = Date()

    override func setUp() {
        super.setUp()
        var fixed = Calendar(identifier: .gregorian)
        fixed.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar = fixed
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12))!
    }

    private func days(_ count: Int, from base: Date? = nil) -> Date {
        calendar.date(byAdding: .day, value: count, to: base ?? now)!
    }

    // MARK: - Streaks

    func testUnscheduledChoreHasNoStreakConcept() {
        XCTAssertNil(SummaryStats.streaks(dates: [now, days(-7)], intervalDays: 0, now: now, calendar: calendar),
                     "a chore without an interval cannot be on time or late")
    }

    func testEmptyHistoryIsAZeroStreak() {
        XCTAssertEqual(SummaryStats.streaks(dates: [], intervalDays: 7, now: now, calendar: calendar),
                       ChoreStreak(current: 0, best: 0))
    }

    func testSingleRecentCompletion() {
        XCTAssertEqual(SummaryStats.streaks(dates: [now], intervalDays: 7, now: now, calendar: calendar),
                       ChoreStreak(current: 1, best: 1))
    }

    func testOnTimeRunKeepsGrowing() {
        // Every 7 days, four completions ending today: the run is 4 and still unbroken.
        let dates = [-21, -14, -7, 0].map { days($0) }
        XCTAssertEqual(SummaryStats.streaks(dates: dates, intervalDays: 7, now: now, calendar: calendar),
                       ChoreStreak(current: 4, best: 4))
    }

    func testStreakBrokenWhenTheLastCompletionIsLate() {
        // Three on-time completions, the most recent 10 days ago on a 7-day schedule:
        // the run still counts as best, but the current streak is broken and reads 0.
        let dates = [days(-24), days(-17), days(-10)]
        XCTAssertEqual(SummaryStats.streaks(dates: dates, intervalDays: 7, now: now, calendar: calendar),
                       ChoreStreak(current: 0, best: 3))
    }

    func testGapOverTheIntervalStartsANewRun() {
        // -20, -13 (gap 7: run of 2), then -2 (gap 11 > 7: a fresh run of 1).
        // Best stays 2; the trailing run is 1 and still within the interval.
        let dates = [days(-20), days(-13), days(-2)]
        XCTAssertEqual(SummaryStats.streaks(dates: dates, intervalDays: 7, now: now, calendar: calendar),
                       ChoreStreak(current: 1, best: 2))
    }

    func testDatesAreSortedBeforeCounting() {
        // The same history handed over unsorted must give the same streaks.
        let dates = [days(0), days(-14), days(-7)]
        XCTAssertEqual(SummaryStats.streaks(dates: dates, intervalDays: 7, now: now, calendar: calendar),
                       ChoreStreak(current: 3, best: 3))
    }

    func testStreaksUseWholeCalendarDays() {
        // Two completions 7 days and 1 hour apart: the gap is still 7 whole days, so the
        // run continues — the streak must not flip based on the time of day.
        let earlier = days(-7).addingTimeInterval(3_600)
        let later = days(0)
        XCTAssertEqual(SummaryStats.streaks(dates: [earlier, later], intervalDays: 7, now: now, calendar: calendar),
                       ChoreStreak(current: 2, best: 2))
    }

    // MARK: - Reporting windows

    func testWeekIntervalCoversNowAndStartsOnTheFirstWeekday() throws {
        let interval = try XCTUnwrap(SummaryPeriod.week.dateInterval(now: now, calendar: calendar))
        XCTAssertTrue(interval.contains(now))
        let startWeekday = calendar.dateComponents([.weekday], from: interval.start).weekday
        XCTAssertEqual(startWeekday, calendar.firstWeekday,
                       "the week must start on the calendar's first weekday, not an arbitrary day")
    }

    func testMonthIntervalRunsFromTheFirstToTheFirstOfMonth() {
        let interval = SummaryPeriod.month.dateInterval(now: now, calendar: calendar)!
        XCTAssertTrue(interval.contains(now))
        let start = calendar.dateComponents([.year, .month, .day], from: interval.start)
        let end = calendar.dateComponents([.year, .month, .day], from: interval.end)
        XCTAssertEqual(start.day, 1)
        XCTAssertEqual(start.month, 12)
        XCTAssertEqual(end.day, 1, "the interval ends at the first of next month…")
        XCTAssertEqual(end.month, 1, "…so an event exactly at midnight on the 1st is outside the window")
    }

    func testIntervalBoundaries() {
        let interval = SummaryPeriod.week.dateInterval(now: now, calendar: calendar)!
        XCTAssertTrue(interval.contains(interval.start), "the window's first instant belongs to the window")
        XCTAssertFalse(interval.contains(interval.start.addingTimeInterval(-1)),
                       "the instant before the window belongs to the previous window")
        XCTAssertEqual(interval.duration, 7 * 86_400, accuracy: 1, "a week is seven days")
    }

    func testPeriodCopy() {
        XCTAssertEqual(SummaryPeriod.week.title, "Week")
        XCTAssertEqual(SummaryPeriod.month.title, "Month")
        XCTAssertEqual(SummaryPeriod.week.phrase, "this week")
        XCTAssertEqual(SummaryPeriod.month.phrase, "this month")
    }
}