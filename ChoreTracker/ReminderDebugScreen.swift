//
//  ReminderDebugScreen.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/13/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

#if DEBUG

import UIKit
import UserNotifications

/// Lists the app's pending local notifications — identifier, trigger, and content — plus the
/// reminder settings and authorization status, for simulator verification of Phase 9's
/// scheduling. Launched with `--debug-notifications`; compiled out of Release builds.
///
/// Follows the `MigrationCheck` / `BackupRoundtripCheck` pattern: a debug-only screen that
/// reads live state rather than a screenshot of it.
final class ReminderDebugScreen: UITableViewController {

    static let launchArgument = "--debug-notifications"

    private struct Row {
        let title: String
        let detail: String
    }

    private var settingRows: [Row] = []
    private var pendingRows: [Row] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Pending Notifications"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .refresh,
                                                           target: self,
                                                           action: #selector(reload))
        reload()
    }

    @objc private func reload() {
        let scheduler = ReminderScheduler.shared
        settingRows = [
            Row(title: "Authorization",
                detail: authorizationStatusText()),
            Row(title: "Daily digest",
                detail: scheduler.digestEnabled
                    ? "On · \(scheduler.digestHour):\(String(format: "%02d", scheduler.digestMinute))"
                    : "Off"),
            Row(title: "Due reminder time",
                detail: "\(scheduler.reminderHour):\(String(format: "%02d", scheduler.reminderMinute))"),
        ]
        if let choreTypes = try? ChoreStore.shared.activeChoreTypes() {
            let enabled = choreTypes
                .filter { scheduler.typeReminderEnabled(for: $0.name ?? "") }
                .map { $0.name ?? "Untitled chore" }
            settingRows.append(Row(title: "Per-type reminders on",
                                   detail: enabled.isEmpty ? "None" : enabled.joined(separator: ", ")))
        }

        UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
            let rows = requests.map { request -> Row in
                let trigger: String
                if let calendar = request.trigger as? UNCalendarNotificationTrigger {
                    let when = calendar.nextTriggerDate()?.debugDescription ?? "?"
                    trigger = calendar.repeats ? "Repeats daily · next \(when)" : "One-shot · \(when)"
                } else {
                    trigger = "Unknown trigger"
                }
                return Row(title: request.identifier,
                           detail: "\(request.content.title) — \(request.content.body) · \(trigger)")
            }
            DispatchQueue.main.async {
                self.pendingRows = rows
                self.tableView.reloadData()
            }
        }
    }

    private func authorizationStatusText() -> String {
        // Synchronous best-effort: the status is cached by the time the screen is up after a
        // toggle; "Unknown" only shows on a cold launch that never asked.
        let semaphore = DispatchSemaphore(value: 0)
        var text = "Unknown"
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined: text = "Not asked yet"
            case .authorized: text = "Authorized"
            case .denied: text = "Denied"
            case .provisional: text = "Provisional"
            case .ephemeral: text = "Ephemeral"
            @unknown default: text = "Unknown"
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 1)
        return text
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Settings" : "Pending (\(pendingRows.count))"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? settingRows.count : pendingRows.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        let row = indexPath.section == 0 ? settingRows[indexPath.row] : pendingRows[indexPath.row]
        config.text = row.title
        config.secondaryText = row.detail
        config.secondaryTextProperties.color = .secondaryLabel
        config.secondaryTextProperties.numberOfLines = 0
        cell.contentConfiguration = config
        return cell
    }
}

#endif