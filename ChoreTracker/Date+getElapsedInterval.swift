//
//  NSDate+getElapsedInterval.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/16/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import Foundation

extension Date {

    /// How long ago this date was, phrased for a list row: "a moment ago", "14 minutes ago",
    /// "3 days ago", "2 years ago".
    ///
    /// The previous version guarded future dates with
    /// `self.timeIntervalSinceNow > Date().timeIntervalSinceNow + 1000`, which can never be true,
    /// and counted only in day/month/year units — so a chore logged a minute ago and one logged
    /// the same morning both read "a moment ago".
    func getElapsedInterval(now: Date = Date()) -> String {
        guard self <= now else { return "Future Date" }

        let calendarUnits = Calendar.current.dateComponents([.year, .month, .day], from: self, to: now)
        if let years = calendarUnits.year, years > 0 { return Self.phrase(years, "year") }
        if let months = calendarUnits.month, months > 0 { return Self.phrase(months, "month") }
        if let days = calendarUnits.day, days > 0 { return Self.phrase(days, "day") }

        let minutes = Int(now.timeIntervalSince(self) / 60)
        if minutes > 0 { return Self.phrase(minutes, "minute") }
        return "a moment ago"
    }

    private static func phrase(_ count: Int, _ unit: String) -> String {
        count == 1 ? "1 \(unit) ago" : "\(count) \(unit)s ago"
    }
}
