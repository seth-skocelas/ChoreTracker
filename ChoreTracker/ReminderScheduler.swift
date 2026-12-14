//
//  ReminderScheduler.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/13/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import Foundation
import UserNotifications

/// The app's local notifications: their settings, their one permission prompt, and the
/// reschedule that keeps them in step with the store.
///
/// Opt-in by construction — nothing here requests authorization at launch; the Manage
/// sheet's Reminders section calls `requestAuthorizationIfNeeded` the first time a toggle
/// turns on. `sync()` is the single reschedule path: `ChoreStore.save()` calls it after
/// every successful write (a Done, an edit, an archive, a reset, an import), and the
/// settings rows call it after a toggle or a time change. Each sync cancels everything
/// pending and rebuilds from the current store state, so a notification can never outlive
/// the fact that scheduled it.
final class ReminderScheduler {

    static let shared = ReminderScheduler()

    private let center = UNUserNotificationCenter.current()

    // MARK: - Settings (UserDefaults)

    static let digestEnabledKey = "Reminders.digestEnabled"
    static let digestHourKey = "Reminders.digestHour"
    static let digestMinuteKey = "Reminders.digestMinute"
    /// The shared hour for per-type due reminders (one row in the Manage sheet, not one per
    /// chore — see the plan's §18 deviation note).
    static let reminderHourKey = "Reminders.reminderHour"
    static let reminderMinuteKey = "Reminders.reminderMinute"

    static func typeEnabledKey(for choreName: String) -> String {
        "Reminders.typeEnabled.\(choreName)"
    }

    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            Self.digestEnabledKey: false,
            Self.digestHourKey: ReminderPlan.defaultDigestHour,
            Self.digestMinuteKey: ReminderPlan.defaultDigestMinute,
            Self.reminderHourKey: ReminderPlan.defaultReminderHour,
            Self.reminderMinuteKey: ReminderPlan.defaultReminderMinute,
        ])
    }

    var digestEnabled: Bool {
        get { defaults.bool(forKey: Self.digestEnabledKey) }
        set { defaults.set(newValue, forKey: Self.digestEnabledKey) }
    }

    var digestHour: Int { defaults.integer(forKey: Self.digestHourKey) }
    var digestMinute: Int { defaults.integer(forKey: Self.digestMinuteKey) }
    var reminderHour: Int { defaults.integer(forKey: Self.reminderHourKey) }
    var reminderMinute: Int { defaults.integer(forKey: Self.reminderMinuteKey) }

    func setDigestTime(hour: Int, minute: Int) {
        defaults.set(hour, forKey: Self.digestHourKey)
        defaults.set(minute, forKey: Self.digestMinuteKey)
    }

    func setReminderTime(hour: Int, minute: Int) {
        defaults.set(hour, forKey: Self.reminderHourKey)
        defaults.set(minute, forKey: Self.reminderMinuteKey)
    }

    func typeReminderEnabled(for choreName: String) -> Bool {
        defaults.bool(forKey: Self.typeEnabledKey(for: choreName))
    }

    func setTypeReminderEnabled(_ enabled: Bool, for choreName: String) {
        defaults.set(enabled, forKey: Self.typeEnabledKey(for: choreName))
    }

    // MARK: - Permission

    /// The first toggle-on's prompt — and the only place authorization is ever requested.
    /// Reports whether notifications are allowed; a denied status answers false without a
    /// prompt, so the caller can point at Settings instead.
    func requestAuthorizationIfNeeded(completion: @escaping (Bool) -> Void) {
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                switch settings.authorizationStatus {
                case .notDetermined:
                    self.center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                        DispatchQueue.main.async { completion(granted) }
                    }
                case .authorized, .provisional, .ephemeral:
                    completion(true)
                default:
                    completion(false)
                }
            }
        }
    }

    // MARK: - Sync

    /// Cancels every pending notification and rebuilds the set from the store: the daily
    /// digest when it is on and something is overdue, and one per opted-in chore type whose
    /// due date lands today at a not-yet-passed reminder time. Cheap enough to run after
    /// every save — the lists are small and the rebuild is a handful of fetches.
    func sync() {
        guard ChoreStore.shared.isAvailable else { return }

        var overdueCount = 0
        var dueTodayReminders: [(choreName: String, fire: Date)] = []

        if let choreTypes = try? ChoreStore.shared.activeChoreTypes() {
            for choreType in choreTypes {
                let status = ChoreStatusCalculator.status(for: choreType)
                if status.section == .overdue {
                    overdueCount += 1
                }
                let name = choreType.name ?? "Untitled chore"
                guard choreType.intervalDays > 0, typeReminderEnabled(for: name) else { continue }
                let dueDate = ChoreStatusCalculator.nextDueDate(for: choreType)
                if let fire = ReminderPlan.reminderFireDate(dueDate: dueDate,
                                                            hour: reminderHour,
                                                            minute: reminderMinute) {
                    dueTodayReminders.append((choreName: name, fire: fire))
                }
            }
        }

        center.removeAllPendingNotificationRequests()

        if ReminderPlan.shouldScheduleDigest(enabled: digestEnabled, overdueCount: overdueCount),
           let message = ReminderPlan.digestMessage(overdueCount: overdueCount) {
            let content = UNMutableNotificationContent()
            content.title = "Chores"
            content.body = message
            // Repeats daily at the chosen hour; a save with nothing overdue cancels it.
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: DateComponents(hour: digestHour, minute: digestMinute),
                repeats: true)
            center.add(UNNotificationRequest(identifier: ReminderPlan.digestIdentifier,
                                             content: content,
                                             trigger: trigger), withCompletionHandler: nil)
        }

        for reminder in dueTodayReminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.choreName
            content.body = ReminderPlan.reminderMessage(choreName: reminder.choreName)
            // A one-shot at the fire date: full calendar components with repeats off fire
            // exactly once, at that moment.
            let fireComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: reminder.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: fireComponents,
                                                        repeats: false)
            center.add(UNNotificationRequest(
                identifier: ReminderPlan.perTypeIdentifier(choreName: reminder.choreName),
                content: content,
                trigger: trigger), withCompletionHandler: nil)
        }
    }
}