//
//  ElapsedIntervalTests.swift
//  ChoreTrackerLogicTests
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import XCTest
@testable import ChoreTracker

/// The "3 days ago" phrasing on list rows. The original implementation counted only
/// day/month/year units (so 1420 minutes read "a moment ago"-adjacent nonsense) and
/// guarded future dates with an impossible comparison; these pin the rewritten rules.
///
/// Month and year phrases come from `Calendar.current` inside the implementation, so
/// those cases anchor their dates with the current calendar too — the relationship
/// between the two dates is what's asserted, never a wall-clock instant.
final class ElapsedIntervalTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func ago(_ seconds: TimeInterval) -> Date {
        now.addingTimeInterval(-seconds)
    }

    private let hour: TimeInterval = 3_600
    private let day: TimeInterval = 86_400

    func testFutureDatesAreReportedAsSuch() {
        XCTAssertEqual(now.addingTimeInterval(60).getElapsedInterval(now: now), "Future Date")
        XCTAssertEqual(now.getElapsedInterval(now: now), "a moment ago", "exactly-now is a moment, not future")
    }

    func testUnderAMinuteIsAMoment() {
        XCTAssertEqual(ago(0).getElapsedInterval(now: now), "a moment ago")
        XCTAssertEqual(ago(59).getElapsedInterval(now: now), "a moment ago")
    }

    func testMinutesAndHours() {
        XCTAssertEqual(ago(60).getElapsedInterval(now: now), "1 minute ago")
        XCTAssertEqual(ago(90 * 60).getElapsedInterval(now: now), "1 hour ago",
                       "90 minutes must read in hours, not minutes — the old day-only counting got this wrong")
        XCTAssertEqual(ago(23 * hour).getElapsedInterval(now: now), "23 hours ago")
    }

    func testDaysAndWeeks() {
        XCTAssertEqual(ago(day).getElapsedInterval(now: now), "1 day ago")
        XCTAssertEqual(ago(3 * day).getElapsedInterval(now: now), "3 days ago")
        XCTAssertEqual(ago(6 * day).getElapsedInterval(now: now), "6 days ago")
        XCTAssertEqual(ago(7 * day).getElapsedInterval(now: now), "1 week ago")
        XCTAssertEqual(ago(42 * day).getElapsedInterval(now: now), "6 weeks ago")
    }

    func testMonthsAndYearsComeFromTheCalendar() {
        let calendar = Calendar.current
        let anchor = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12))!

        // Weeks are stepped from raw seconds up to 52 days ("7 weeks ago" at 51 days);
        // past that the calendar decides, because months and years are not fixed counts
        // of days.
        let fiftyOneDays = anchor.addingTimeInterval(-51 * 86_400)
        XCTAssertEqual(fiftyOneDays.getElapsedInterval(now: anchor), "7 weeks ago")

        let sixtyDays = anchor.addingTimeInterval(-60 * 86_400)
        XCTAssertEqual(sixtyDays.getElapsedInterval(now: anchor), "1 month ago",
                       "60 days is past the weeks ceiling, so the calendar counts months")

        let twoYears = calendar.date(byAdding: .year, value: -2, to: anchor)!
        XCTAssertEqual(twoYears.getElapsedInterval(now: anchor), "2 years ago")

        // 25 months reads in years (the bigger unit wins), not "25 months ago".
        let twentyFiveMonths = calendar.date(byAdding: .month, value: -25, to: anchor)!
        XCTAssertEqual(twentyFiveMonths.getElapsedInterval(now: anchor), "2 years ago")
    }

    func testPluralization() {
        XCTAssertEqual(ago(2 * 60).getElapsedInterval(now: now), "2 minutes ago")
        XCTAssertEqual(ago(2 * hour).getElapsedInterval(now: now), "2 hours ago")
        XCTAssertEqual(ago(2 * day).getElapsedInterval(now: now), "2 days ago")
        XCTAssertEqual(ago(2 * 7 * day).getElapsedInterval(now: now), "2 weeks ago")
    }
}