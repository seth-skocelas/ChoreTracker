//
//  ChoreStatus.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/8/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import Foundation

/// The home list's sections, in display order. "No schedule" is last and only appears when it
/// holds chores: types that have been logged but carry no schedule yet.
enum ChoreSection: Int, CaseIterable {
    case overdue
    case dueToday
    case upcoming
    case neverLogged
    case noSchedule

    var title: String {
        switch self {
        case .overdue: return "Overdue"
        case .dueToday: return "Due Today"
        case .upcoming: return "Upcoming"
        case .neverLogged: return "Never Logged"
        case .noSchedule: return "No Schedule"
        }
    }
}

/// One chore's schedule state at one moment. The associated values are whole calendar days, so
/// the same number renders the chip, the VoiceOver phrase, and the sort order.
enum ChoreDueStatus: Equatable {
    case overdue(days: Int)
    case dueToday
    case upcoming(days: Int)
    case neverLogged
    case noSchedule

    var section: ChoreSection {
        switch self {
        case .overdue: return .overdue
        case .dueToday: return .dueToday
        case .upcoming: return .upcoming
        case .neverLogged: return .neverLogged
        case .noSchedule: return .noSchedule
        }
    }

    /// The status chip text, or nil when the row shows no chip (nothing is due, or there is no
    /// schedule to be due by).
    var chipText: String? {
        switch self {
        case .overdue(let days): return "Overdue \(days)d"
        case .dueToday: return "Due Today"
        case .upcoming(let days): return "Due in \(days)d"
        case .neverLogged, .noSchedule: return nil
        }
    }

    /// How VoiceOver reads the status inside a row label, e.g. "Vacuum, overdue by 3 days".
    var voiceOverPhrase: String {
        switch self {
        case .overdue(let days): return days == 1 ? "overdue by 1 day" : "overdue by \(days) days"
        case .dueToday: return "due today"
        case .upcoming(let days): return days == 1 ? "due in 1 day" : "due in \(days) days"
        case .neverLogged: return "never logged"
        case .noSchedule: return "no schedule"
        }
    }
}

/// What a home row needs to render: the status, and the due date behind it.
struct ChoreStatus {
    let dueStatus: ChoreDueStatus
    let dueDate: Date?

    var section: ChoreSection { dueStatus.section }
    var chipText: String? { dueStatus.chipText }
}

/// Pure due-date math, kept out of the view layer so it can be unit tested without Core Data
/// (Phase 5) and so every screen reads a chore's state the same way.
enum ChoreStatusCalculator {

    /// The next date the chore is expected: an explicit `dueDate` wins, otherwise the most recent
    /// log plus the interval. nil when there is no schedule to compute one from.
    static func nextDueDate(for choreType: ChoreType,
                            now: Date = Date(),
                            calendar: Calendar = .current) -> Date? {
        nextDueDate(intervalDays: choreType.intervalDays,
                    dueDate: choreType.dueDate,
                    mostRecent: choreType.mostRecent as Date?,
                    calendar: calendar)
    }

    static func nextDueDate(intervalDays: Int32,
                            dueDate: Date?,
                            mostRecent: Date?,
                            calendar: Calendar = .current) -> Date? {
        if let dueDate { return dueDate }
        guard intervalDays > 0, let mostRecent else { return nil }
        return calendar.date(byAdding: .day, value: Int(intervalDays), to: mostRecent)
    }

    /// The chore's state right now: which section it belongs in, and what its chip says.
    static func status(for choreType: ChoreType,
                       now: Date = Date(),
                       calendar: Calendar = .current) -> ChoreStatus {
        status(intervalDays: choreType.intervalDays,
               dueDate: choreType.dueDate,
               mostRecent: choreType.mostRecent as Date?,
               now: now,
               calendar: calendar)
    }

    static func status(intervalDays: Int32,
                       dueDate: Date?,
                       mostRecent: Date?,
                       now: Date = Date(),
                       calendar: Calendar = .current) -> ChoreStatus {
        guard let due = nextDueDate(intervalDays: intervalDays,
                                    dueDate: dueDate,
                                    mostRecent: mostRecent,
                                    calendar: calendar) else {
            // No schedule to be due by: a logged chore waits in "No schedule", an unlogged one in
            // "Never logged".
            let dueStatus: ChoreDueStatus = mostRecent != nil ? .noSchedule : .neverLogged
            return ChoreStatus(dueStatus: dueStatus, dueDate: nil)
        }

        let days = wholeDays(from: due, to: now, calendar: calendar)
        let dueStatus: ChoreDueStatus
        if days > 0 {
            dueStatus = .overdue(days: days)
        } else if days == 0 {
            dueStatus = .dueToday
        } else {
            dueStatus = .upcoming(days: -days)
        }
        return ChoreStatus(dueStatus: dueStatus, dueDate: due)
    }

    /// Whole calendar days between two dates, ignoring the time of day, so "due today" does not
    /// flip at midnight-to-midnight boundaries mid-conversation.
    private static func wholeDays(from start: Date, to end: Date, calendar: Calendar) -> Int {
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.startOfDay(for: end)
        return calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0
    }
}