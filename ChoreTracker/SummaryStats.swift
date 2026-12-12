//
//  SummaryStats.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import Foundation

/// The reporting window the summary screen toggles between.
enum SummaryPeriod: String, CaseIterable {
    case week
    case month

    /// The segment title.
    var title: String {
        switch self {
        case .week: return "Week"
        case .month: return "Month"
        }
    }

    /// "this week" / "this month", for sentence-case copy like "12 done this week".
    var phrase: String {
        switch self {
        case .week: return "this week"
        case .month: return "this month"
        }
    }

    /// The half-open interval covering the current calendar week or month, per the caller's
    /// calendar. Events are counted when their date falls inside it.
    func dateInterval(now: Date = Date(), calendar: Calendar = .current) -> DateInterval? {
        switch self {
        case .week: return calendar.dateInterval(of: .weekOfYear, for: now)
        case .month: return calendar.dateInterval(of: .month, for: now)
        }
    }
}

/// A chore's position in one reporting window: how much of the window's work it carried, and
/// how its completion rhythm looks against its schedule.
struct ChoreSummaryRow: Identifiable {
    let choreType: ChoreType
    /// Completions inside the window.
    let count: Int
    /// `count` as a fraction of the window's total completions (0 when the total is 0).
    let share: Double
    /// Current and best on-time streak, or nil for a chore without a schedule.
    let streak: ChoreStreak?
    /// The most recent completion overall, which may predate the window.
    let lastDone: Date?

    /// Stable identity for the chart: one bar per chore type, never per reload.
    var id: ObjectIdentifier { ObjectIdentifier(choreType) }
}

/// Consecutive-completion streaks for one chore. A streak is a run of consecutive completions
/// where each gap stays within the chore's interval; `current` is the trailing run and is 0
/// once the last completion is older than the interval (the streak is broken).
struct ChoreStreak: Equatable {
    let current: Int
    let best: Int
}

/// One chore's completions inside a window, ready to render.
struct PeriodSummary {
    let total: Int
    let daysWithCompletions: Int
    let choresWithCompletions: Int
    let rows: [ChoreSummaryRow]
}

/// The summary screen's math, kept free of Core Data fetching and of the view layer so the
/// rules live in one readable place — the same split `ChoreStatusCalculator` made for due dates.
enum SummaryStats {

    /// Builds one window's summary from every event in the store.
    ///
    /// - Parameters:
    ///   - period: the window to count.
    ///   - choreTypes: every chore type the events may belong to, archived included — an
    ///     archived chore still carries its history into the window.
    ///   - events: every event in the store. Events without a date or without a chore type
    ///     cannot be placed and are skipped.
    ///   - now: the moment "current streak" is measured against.
    static func summary(for period: SummaryPeriod,
                        choreTypes: [ChoreType],
                        events: [ChoreEvent],
                        now: Date = Date(),
                        calendar: Calendar = .current) -> PeriodSummary {
        guard let interval = period.dateInterval(now: now, calendar: calendar) else {
            return PeriodSummary(total: 0, daysWithCompletions: 0, choresWithCompletions: 0, rows: [])
        }

        // Completions per chore inside the window, and the distinct days they fall on.
        var counts: [ObjectIdentifier: Int] = [:]
        var loggedDays = Set<Date>()
        for event in events {
            guard let date = event.date as Date?,
                  let choreType = event.choreType,
                  interval.contains(date) else { continue }
            counts[ObjectIdentifier(choreType), default: 0] += 1
            loggedDays.insert(calendar.startOfDay(for: date))
        }

        let total = counts.values.reduce(0, +)
        guard total > 0 else {
            return PeriodSummary(total: 0, daysWithCompletions: 0, choresWithCompletions: 0, rows: [])
        }

        // All completion dates per chore, for the streaks and the "last done" line. Streaks are
        // a history property, so they are computed from every date, not just the window's.
        var datesByChore: [ObjectIdentifier: [Date]] = [:]
        for event in events {
            guard let date = event.date as Date?, let choreType = event.choreType else { continue }
            datesByChore[ObjectIdentifier(choreType), default: []].append(date)
        }

        let typesByID = Dictionary(uniqueKeysWithValues: choreTypes.map { (ObjectIdentifier($0), $0) })
        var rows: [ChoreSummaryRow] = counts.compactMap { key, count in
            guard let choreType = typesByID[key] else { return nil }
            let dates = datesByChore[key] ?? []
            return ChoreSummaryRow(choreType: choreType,
                                   count: count,
                                   share: Double(count) / Double(total),
                                   streak: streaks(dates: dates,
                                                   intervalDays: choreType.intervalDays,
                                                   now: now,
                                                   calendar: calendar),
                                   lastDone: dates.max())
        }
        // Most-done first; ties alphabetically so the list never jitters between reloads.
        rows.sort { lhs, rhs in
            lhs.count == rhs.count
                ? (lhs.choreType.name ?? "") < (rhs.choreType.name ?? "")
                : lhs.count > rhs.count
        }

        return PeriodSummary(total: total,
                             daysWithCompletions: loggedDays.count,
                             choresWithCompletions: rows.count,
                             rows: rows)
    }

    /// Current and best streaks for one chore's completion dates.
    ///
    /// A run continues while the gap between consecutive completions is within the interval;
    /// the first over-interval gap starts a new run. `best` is the longest run in the history;
    /// `current` is the trailing run, but only while the chore is still on time — once the last
    /// completion is older than the interval the streak is broken and reads 0. An unscheduled
    /// chore (interval 0) has no on-time concept and gets nil.
    static func streaks(dates: [Date],
                        intervalDays: Int32,
                        now: Date = Date(),
                        calendar: Calendar = .current) -> ChoreStreak? {
        guard intervalDays > 0 else { return nil }
        let sorted = dates.sorted()
        guard let last = sorted.last else { return ChoreStreak(current: 0, best: 0) }

        var best = 1
        var trailing = 1
        for index in 1..<sorted.count {
            let gap = wholeDays(from: sorted[index - 1], to: sorted[index], calendar: calendar)
            if gap <= Int(intervalDays) {
                trailing += 1
                best = max(best, trailing)
            } else {
                trailing = 1
            }
        }

        let daysSinceLast = wholeDays(from: last, to: now, calendar: calendar)
        let current = daysSinceLast <= Int(intervalDays) ? trailing : 0
        return ChoreStreak(current: current, best: best)
    }

    /// Whole calendar days between two dates, ignoring the time of day — the same rule
    /// `ChoreStatusCalculator` uses for due dates, so a streak never flips mid-conversation.
    private static func wholeDays(from start: Date, to end: Date, calendar: Calendar) -> Int {
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        return calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0
    }
}