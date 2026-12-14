//
//  NotificationPlan.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/13/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import Foundation

/// The scheduling decisions for the app's local notifications — which ones exist, when they
/// fire, and what they say — as pure functions.
///
/// No `UNUserNotificationCenter`, no Core Data: `ReminderScheduler` turns these answers into
/// requests, and `ChoreTrackerLogicTests` pins them without a simulator. The digest count and
/// the per-type "due today" test come from the same `ChoreStatusCalculator` the home list's
/// Overdue section uses, so a notification can never disagree with the list it summarizes.
enum ReminderPlan {

    // MARK: - Identifiers

    /// The daily overdue digest's identifier. One digest exists at a time; rescheduling
    /// replaces it.
    static let digestIdentifier = "com.SJS.ChoreTracker.reminders.digest"

    /// A chore type's one-shot due reminder. Keyed by name — the same key the Manage sheet's
    /// rows use — so a rename retires the old reminder and the new name gets its own. Two
    /// types sharing a name share one reminder (the backup's name-collision edge, here too).
    static func perTypeIdentifier(choreName: String) -> String {
        "com.SJS.ChoreTracker.reminders.type.\(choreName)"
    }

    // MARK: - Defaults

    /// The sane default hours for both times: 9:00 AM, picked by the user from the Manage
    /// sheet's time rows.
    static let defaultDigestHour = 9
    static let defaultDigestMinute = 0
    static let defaultReminderHour = 9
    static let defaultReminderMinute = 0

    // MARK: - Content

    /// The digest body, or nil when nothing is overdue (and no digest is scheduled).
    /// Pluralized: "1 chore is overdue" vs. "3 chores are overdue".
    static func digestMessage(overdueCount: Int) -> String? {
        guard overdueCount > 0 else { return nil }
        return overdueCount == 1 ? "1 chore is overdue" : "\(overdueCount) chores are overdue"
    }

    /// Whether the daily digest should be scheduled right now: opted in and something to say.
    static func shouldScheduleDigest(enabled: Bool, overdueCount: Int) -> Bool {
        enabled && overdueCount > 0
    }

    /// A per-type reminder's body: the chore by name, due today.
    static func reminderMessage(choreName: String) -> String {
        "\(choreName) is due today"
    }

    // MARK: - Timing

    /// The one-shot fire date for a per-type reminder: the due date's calendar day at the
    /// chosen hour and minute — but only when that moment is still ahead.
    ///
    /// nil when the type has no computed due date, when the due date is not today (the digest
    /// covers overdue chores; an upcoming one is not yet due), or when the chosen time has
    /// already passed today. A Done, an archive, or an edit moves the due date and the next
    /// `ChoreStore` save reschedules from scratch, so a stale fire date cannot linger.
    static func reminderFireDate(dueDate: Date?,
                                 hour: Int,
                                 minute: Int,
                                 now: Date = Date(),
                                 calendar: Calendar = .current) -> Date? {
        guard let dueDate, calendar.isDate(dueDate, inSameDayAs: now) else { return nil }
        guard let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: dueDate) else {
            return nil
        }
        return fire > now ? fire : nil
    }
}