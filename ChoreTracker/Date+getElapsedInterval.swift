//
//  NSDate+getElapsedInterval.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/16/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import Foundation

extension Date {

    /// How long ago this date was, phrased for a list row: "a moment ago", "40 minutes ago",
    /// "23 hours ago", "3 days ago", "6 weeks ago", "2 years ago".
    ///
    /// The previous version guarded future dates with
    /// `self.timeIntervalSinceNow > Date().timeIntervalSinceNow + 1000`, which can never be true,
    /// and counted only in day/month/year units — so a chore logged a minute ago and one logged
    /// the same morning both read "a moment ago", and 1420 minutes was reported instead of
    /// "23 hours ago" because a calendar day had not rolled over yet.
    ///
    /// Weeks up are stepped from raw seconds, which is what a reader means by "6 weeks ago";
    /// months and years come from the calendar, because neither is a fixed number of days.
    func getElapsedInterval(now: Date = Date()) -> String {
        guard self <= now else { return "Future Date" }

        let elapsed = now.timeIntervalSince(self)
        let hour: TimeInterval = 3_600
        let day: TimeInterval = 86_400

        if elapsed < 60 { return "a moment ago" }
        if elapsed < hour { return Self.phrase(Int(elapsed / 60), "minute") }
        if elapsed < day { return Self.phrase(Int(elapsed / hour), "hour") }
        if elapsed < 7 * day { return Self.phrase(Int(elapsed / day), "day") }
        if elapsed < 52 * day { return Self.phrase(Int(elapsed / (7 * day)), "week") }

        // Months and years are calendar units, not fixed counts of days.
        let units = Calendar.current.dateComponents([.year, .month], from: self, to: now)
        if let years = units.year, years > 0 { return Self.phrase(years, "year") }
        if let months = units.month, months > 0 { return Self.phrase(months, "month") }
        return Self.phrase(Int(elapsed / (7 * day)), "week")
    }

    private static func phrase(_ count: Int, _ unit: String) -> String {
        count == 1 ? "1 \(unit) ago" : "\(count) \(unit)s ago"
    }
}
