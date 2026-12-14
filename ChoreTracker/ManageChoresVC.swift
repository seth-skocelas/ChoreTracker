//
//  ManageChoresVC.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/8/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

/// The "Manage Chores" sheet: the chore list as user data — add, rename, schedule, archive,
/// delete, and reorder chore types — plus the Reminders section: the daily overdue digest
/// toggle and time, the per-chore due-reminder toggles, and the shared reminder time — and
/// the Backup section: export the whole store to a JSON file (or its CSV companion) through
/// the share sheet, or import a JSON backup back (replacing all data, after a confirmation
/// that names both sides' counts). The Data section's reset erases everything, after its own
/// counting confirmation. Presented as a page sheet from the home screen.
///
/// Tapping a chore row opens an action sheet; "Edit" switches the list into reorder-and-delete
/// mode; archived types collect in their own section.
final class ManageChoresVC: UITableViewController, UIDocumentPickerDelegate {

    private let store = ChoreStore.shared

    private var activeChores: [ChoreType] = []
    private var archivedChores: [ChoreType] = []
    private var editButton: UIBarButtonItem?

    /// Called after every successful edit, so the presenting screen can refresh while the sheet
    /// is still open.
    var onChanges: (() -> Void)?

    private let cellIdentifier = "ManageCell"

    /// The backup section's action rows. Identifiers so a UI test can find them without
    /// depending on the copy.
    static let exportRowIdentifier = "exportBackupRow"
    static let exportCSVRowIdentifier = "exportCSVRow"
    static let importRowIdentifier = "importBackupRow"
    /// The Data section's single row.
    static let resetRowIdentifier = "resetAllDataRow"
    /// The Reminders section's rows: the digest toggle, the two time rows, and one toggle
    /// per scheduled chore. Identifiers so a UI test can find them without the copy.
    static let digestToggleRowIdentifier = "digestToggleRow"
    static let digestTimeRowIdentifier = "digestTimeRow"
    static let reminderTimeRowIdentifier = "reminderTimeRow"
    static func remindRowIdentifier(for choreName: String) -> String { "remindRow-\(choreName)" }

    /// Which block of rows one section shows. The reminders section follows the chore
    /// sections; the backup section is second-to-last; the reset section is always last.
    private enum SectionKind {
        case chores
        case archived
        case reminders
        case backup
        case reset
    }

    private var sectionKinds: [SectionKind] {
        var kinds: [SectionKind] = [.chores]
        if !archivedChores.isEmpty { kinds.append(.archived) }
        kinds.append(.reminders)
        kinds.append(.backup)
        kinds.append(.reset)
        return kinds
    }

    init() {
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Manage Chores"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: cellIdentifier)
        // Found by UI tests without depending on the copy — and without matching the home
        // list's rows, which reload underneath the sheet while it is open.
        tableView.accessibilityIdentifier = "manageChoresTable"

        // Row text reflows when the Dynamic Type size changes while the sheet is open.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (vc: ManageChoresVC, _) in
            vc.tableView.reloadData()
        }

        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done,
                                                           target: self,
                                                           action: #selector(dismissSheet))
        let editItem = UIBarButtonItem(title: "Edit", style: .plain, target: self, action: #selector(toggleEditing))
        let addItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(promptToAdd))
        editButton = editItem
        navigationItem.rightBarButtonItems = [editItem, addItem]

        reload()
    }

    // MARK: - Loading

    private func reload() {
        do {
            activeChores = try store.activeChoreTypes()
            archivedChores = try store.archivedChoreTypes()
        } catch {
            presentStoreError(error)
        }
        tableView.reloadData()
    }

    // MARK: - Table view data source

    override func numberOfSections(in tableView: UITableView) -> Int {
        sectionKinds.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch sectionKinds[section] {
        case .chores: return "Chores"
        case .archived: return "Archived"
        case .reminders: return "Reminders"
        case .backup: return "Backup"
        case .reset: return "Data"
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sectionKinds[section] {
        case .chores: return activeChores.count
        case .archived: return archivedChores.count
        case .reminders: return 3 + schedulableChores.count
        case .backup: return 3
        case .reset: return 1
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellIdentifier, for: indexPath)
        var config = cell.defaultContentConfiguration()

        switch sectionKinds[indexPath.section] {
        case .chores, .archived:
            let chore = chore(at: indexPath)
            let name = chore.name ?? "Untitled chore"
            config.text = name
            config.secondaryText = detailText(for: chore)
            config.secondaryTextProperties.color = .secondaryLabel
            // Found by UI tests without depending on the copy — the same reason the backup
            // rows carry identifiers. The configuration's text views are double-exposed in
            // the accessibility tree, so a text query cannot single a row out; the cell can.
            cell.accessibilityIdentifier = "manageChoreCell-\(name)"
        case .reminders:
            configureReminderRow(cell, config: &config, at: indexPath)
        case .backup:
            switch indexPath.row {
            case 0:
                config.text = "Export Backup…"
                config.secondaryText = "Save a JSON copy of every chore and entry"
                cell.accessibilityIdentifier = Self.exportRowIdentifier
            case 1:
                config.text = "Export CSV…"
                config.secondaryText = "Save a CSV copy of every chore and entry"
                cell.accessibilityIdentifier = Self.exportCSVRowIdentifier
            default:
                config.text = "Import Backup…"
                config.secondaryText = "Replace all data with a backup file"
                cell.accessibilityIdentifier = Self.importRowIdentifier
            }
            config.secondaryTextProperties.color = .secondaryLabel
        case .reset:
            config.text = "Reset all data…"
            config.secondaryText = "Delete every chore and logged entry"
            // Destructive actions read red in every appearance — the confirmation still
            // guards the tap; the color only warns before it.
            config.textProperties.color = .systemRed
            cell.accessibilityIdentifier = Self.resetRowIdentifier
        }
        // At accessibility sizes the row titles and their subtitles wrap instead of
        // truncating (the rule the custom rows use); at regular sizes they stay single-line.
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            config.textProperties.numberOfLines = 0
            config.secondaryTextProperties.numberOfLines = 0
        }
        cell.contentConfiguration = config
        return cell
    }

    private func chore(at indexPath: IndexPath) -> ChoreType {
        indexPath.section == 0 ? activeChores[indexPath.row] : archivedChores[indexPath.row]
    }

    /// "Every 7 days", "Every day", "No schedule", or "Archived" — enough context to act on a row
    /// without opening it.
    private func detailText(for chore: ChoreType) -> String {
        if chore.archivedAt != nil { return "Archived" }
        guard chore.intervalDays > 0 else { return "No schedule" }
        return chore.intervalDays == 1 ? "Every day" : "Every \(chore.intervalDays) days"
    }

    // MARK: - Reminders

    /// The chore types a per-type reminder could ever fire for: scheduled ones only. A type
    /// with no interval has no due date, so its toggle would promise nothing.
    private var schedulableChores: [ChoreType] {
        activeChores.filter { $0.intervalDays > 0 }
    }

    /// How many active chores the home list counts as overdue — the same `ChoreStatusCalculator`
    /// the sections use, so the digest's count and the Overdue section can never disagree.
    private func overdueCount() -> Int {
        activeChores.reduce(0) { $0 + (ChoreStatusCalculator.status(for: $1).section == .overdue ? 1 : 0) }
    }

    private func timeString(hour: Int, minute: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        return formatter.string(from: Calendar.current.date(from: components) ?? Date())
    }

    /// The Reminders section's rows: the digest toggle, the two time rows, and one toggle per
    /// scheduled chore. A reused cell drops its old switch before the new one is added.
    private func configureReminderRow(_ cell: UITableViewCell,
                                      config: inout UIListContentConfiguration,
                                      at indexPath: IndexPath) {
        cell.subviews.filter { $0 is UISwitch }.forEach { $0.removeFromSuperview() }
        let scheduler = ReminderScheduler.shared
        switch indexPath.row {
        case 0:
            config.text = "Daily Overdue Digest"
            config.secondaryText = scheduler.digestEnabled
                ? "\(timeString(hour: scheduler.digestHour, minute: scheduler.digestMinute)) · \(overdueCount()) overdue"
                : "A daily count of overdue chores"
            cell.accessibilityIdentifier = Self.digestToggleRowIdentifier
            addToggle(to: cell, isOn: scheduler.digestEnabled,
                      action: #selector(digestToggled(_:)), tag: 0)
        case 1:
            config.text = "Digest Time"
            config.secondaryText = timeString(hour: scheduler.digestHour, minute: scheduler.digestMinute)
            cell.accessibilityIdentifier = Self.digestTimeRowIdentifier
        case 2:
            config.text = "Due Reminder Time"
            config.secondaryText = "When a chore is due today · \(timeString(hour: scheduler.reminderHour, minute: scheduler.reminderMinute))"
            cell.accessibilityIdentifier = Self.reminderTimeRowIdentifier
        default:
            let name = schedulableChores[indexPath.row - 3].name ?? "Untitled chore"
            config.text = "Remind when \(name) is due"
            config.secondaryText = "At \(timeString(hour: scheduler.reminderHour, minute: scheduler.reminderMinute))"
            cell.accessibilityIdentifier = Self.remindRowIdentifier(for: name)
            addToggle(to: cell, isOn: scheduler.typeReminderEnabled(for: name),
                      action: #selector(typeToggled(_:)), tag: indexPath.row)
        }
        config.secondaryTextProperties.color = .secondaryLabel
    }

    private func addToggle(to cell: UITableViewCell, isOn: Bool, action: Selector, tag: Int) {
        let toggle = UISwitch()
        toggle.isOn = isOn
        toggle.addTarget(self, action: action, for: .valueChanged)
        toggle.tag = tag
        toggle.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(toggle)
        NSLayoutConstraint.activate([
            toggle.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -16),
            toggle.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
    }

    @objc private func digestToggled(_ sender: UISwitch) {
        setDigestEnabled(sender.isOn)
    }

    @objc private func typeToggled(_ sender: UISwitch) {
        let name = schedulableChores[sender.tag - 3].name ?? "Untitled chore"
        setTypeReminderEnabled(sender.isOn, for: name)
    }

    /// Flips the digest toggle. Turning it on is the one place authorization is ever
    /// requested: a denied (or never-granted) status leaves the switch off and points at
    /// Settings instead, so the toggle never lies about its state.
    private func setDigestEnabled(_ enabled: Bool) {
        let scheduler = ReminderScheduler.shared
        guard enabled else {
            scheduler.digestEnabled = false
            scheduler.sync()
            tableView.reloadData()
            return
        }
        scheduler.requestAuthorizationIfNeeded { [weak self] granted in
            guard let self else { return }
            if granted {
                scheduler.digestEnabled = true
                scheduler.sync()
            } else {
                self.presentNotificationsDeniedAlert()
            }
            self.tableView.reloadData()
        }
    }

    private func setTypeReminderEnabled(_ enabled: Bool, for name: String) {
        let scheduler = ReminderScheduler.shared
        guard enabled else {
            scheduler.setTypeReminderEnabled(false, for: name)
            scheduler.sync()
            tableView.reloadData()
            return
        }
        scheduler.requestAuthorizationIfNeeded { [weak self] granted in
            guard let self else { return }
            if granted {
                scheduler.setTypeReminderEnabled(true, for: name)
            } else {
                self.presentNotificationsDeniedAlert()
            }
            self.tableView.reloadData()
        }
    }

    private func presentNotificationsDeniedAlert() {
        let alert = UIAlertController(
            title: "Notifications Are Off",
            message: "ChoreTracker can't send reminders until you allow notifications for it in the Settings app.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presentAfterDismissal(alert)
    }

    private func promptForDigestTime() {
        promptForTime(title: "Digest Time",
                      hour: ReminderScheduler.shared.digestHour,
                      minute: ReminderScheduler.shared.digestMinute) { hour, minute in
            ReminderScheduler.shared.setDigestTime(hour: hour, minute: minute)
            ReminderScheduler.shared.sync()
            self.tableView.reloadData()
        }
    }

    private func promptForReminderTime() {
        promptForTime(title: "Due Reminder Time",
                      hour: ReminderScheduler.shared.reminderHour,
                      minute: ReminderScheduler.shared.reminderMinute) { hour, minute in
            ReminderScheduler.shared.setReminderTime(hour: hour, minute: minute)
            ReminderScheduler.shared.sync()
            self.tableView.reloadData()
        }
    }

    /// A time-of-day picker in an alert. The wheels style keeps it to one screen at every
    /// text size, and the alert's own buttons stay reachable.
    private func promptForTime(title: String, hour: Int, minute: Int,
                               completion: @escaping (Int, Int) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        let picker = UIDatePicker()
        picker.preferredDatePickerStyle = .wheels
        picker.datePickerMode = .time
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        picker.date = Calendar.current.date(from: components) ?? Date()
        picker.translatesAutoresizingMaskIntoConstraints = false
        alert.view.addSubview(picker)
        NSLayoutConstraint.activate([
            picker.leadingAnchor.constraint(equalTo: alert.view.leadingAnchor, constant: 16),
            picker.trailingAnchor.constraint(equalTo: alert.view.trailingAnchor, constant: -16),
            picker.topAnchor.constraint(equalTo: alert.view.topAnchor, constant: 8),
            picker.bottomAnchor.constraint(equalTo: alert.view.bottomAnchor, constant: -8),
        ])
        alert.addAction(UIAlertAction(title: "Save", style: .default) { _ in
            let picked = Calendar.current.dateComponents([.hour, .minute], from: picker.date)
            completion(picked.hour ?? hour, picked.minute ?? minute)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - Editing mode: reorder and delete

    @objc private func toggleEditing() {
        let editing = !tableView.isEditing
        tableView.setEditing(editing, animated: true)
        editButton?.title = editing ? "Done" : "Edit"
    }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        sectionKinds[indexPath.section] == .chores && tableView.isEditing
    }

    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath,
                            to destinationIndexPath: IndexPath) {
        guard sectionKinds[sourceIndexPath.section] == .chores,
              sectionKinds[destinationIndexPath.section] == .chores else { return }
        let moved = activeChores.remove(at: sourceIndexPath.row)
        activeChores.insert(moved, at: destinationIndexPath.row)
        mutate { try store.reorderChoreTypes(activeChores) }
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        // Action rows are not data: they never carry a delete control.
        isActionSection(indexPath.section) ? .none : .delete
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle,
                            forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, !isActionSection(indexPath.section) else { return }
        confirmDelete(chore(at: indexPath))
    }

    /// Whether a section holds action rows (reminders, backup, reset) rather than chore
    /// data: none of them carry a delete control.
    private func isActionSection(_ section: Int) -> Bool {
        let kind = sectionKinds[section]
        return kind == .reminders || kind == .backup || kind == .reset
    }

    // MARK: - Row actions

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !tableView.isEditing else { return }

        switch sectionKinds[indexPath.section] {
        case .reminders:
            switch indexPath.row {
            case 0:
                setDigestEnabled(!ReminderScheduler.shared.digestEnabled)
            case 1:
                promptForDigestTime()
            case 2:
                promptForReminderTime()
            default:
                let name = schedulableChores[indexPath.row - 3].name ?? "Untitled chore"
                setTypeReminderEnabled(!ReminderScheduler.shared.typeReminderEnabled(for: name),
                                       for: name)
            }
        case .backup:
            switch indexPath.row {
            case 0: exportBackup()
            case 1: exportCSV()
            default: importBackup()
            }
        case .reset:
            confirmReset()
        case .chores, .archived:
            presentRowActions(for: chore(at: indexPath))
        }
    }

    private func presentRowActions(for chore: ChoreType) {
        let sheet = UIAlertController(title: chore.name ?? "Chore", message: nil, preferredStyle: .actionSheet)

        sheet.addAction(UIAlertAction(title: "Rename…", style: .default) { [weak self] _ in
            self?.promptToRename(chore)
        })
        sheet.addAction(UIAlertAction(title: "Set Schedule…", style: .default) { [weak self] _ in
            self?.promptForSchedule(chore)
        })
        if chore.archivedAt == nil {
            sheet.addAction(UIAlertAction(title: "Archive", style: .default) { [weak self] _ in
                self?.mutate { try self?.store.archiveChoreType(chore) }
                self?.reload()
            })
        } else {
            sheet.addAction(UIAlertAction(title: "Unarchive", style: .default) { [weak self] _ in
                self?.mutate { try self?.store.unarchiveChoreType(chore) }
                self?.reload()
            })
        }
        sheet.addAction(UIAlertAction(title: "Delete…", style: .destructive) { [weak self] _ in
            self?.confirmDelete(chore)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        // Action sheets need an anchor on iPad; the app is iPhone-shaped, but be safe.
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = tableView
            popover.sourceRect = CGRect(x: tableView.bounds.midX,
                                        y: tableView.bounds.midY,
                                        width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    // MARK: - Prompts

    @objc private func promptToAdd() {
        promptForName(title: "New Chore", confirmTitle: "Add") { [weak self] name in
            self?.mutate { _ = try self?.store.createChoreType(name: name) }
            self?.reload()
        }
    }

    private func promptToRename(_ chore: ChoreType) {
        promptForName(title: "Rename Chore",
                      confirmTitle: "Rename",
                      initialText: chore.name ?? "") { [weak self] newName in
            self?.mutate { try self?.store.renameChoreType(chore, to: newName) }
            self?.reload()
        }
    }

    private func promptForName(title: String,
                               confirmTitle: String,
                               initialText: String = "",
                               completion: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = initialText
            field.placeholder = "Chore name"
            field.autocapitalizationType = .words
        }
        alert.addAction(UIAlertAction(title: confirmTitle, style: .default) { _ in
            let name = alert.textFields?.first?.text ?? ""
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            completion(name)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentAfterDismissal(alert)
    }

    private func promptForSchedule(_ chore: ChoreType) {
        let alert = UIAlertController(
            title: "Schedule",
            message: "How often should this chore be done? Enter a whole number of days, or clear the schedule.",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.text = chore.intervalDays > 0 ? String(chore.intervalDays) : ""
            field.placeholder = "Days, e.g. 7"
            field.keyboardType = .numberPad
        }
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            guard let self else { return }
            let text = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let days = Int(text), days > 0 else {
                let invalid = UIAlertController(title: "Enter a whole number of days",
                                                message: "For example, 7 for a weekly chore. Use “Clear Schedule” to remove it.",
                                                preferredStyle: .alert)
                invalid.addAction(UIAlertAction(title: "OK", style: .default))
                self.presentAfterDismissal(invalid)
                return
            }
            self.mutate { try self.store.setSchedule(for: chore, intervalDays: Int32(days)) }
            self.reload()
        })
        alert.addAction(UIAlertAction(title: "Clear Schedule", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.mutate { try self.store.setSchedule(for: chore, intervalDays: 0) }
            self.reload()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentAfterDismissal(alert)
    }

    private func confirmDelete(_ chore: ChoreType) {
        let name = chore.name ?? "this chore"
        let alert = UIAlertController(
            title: "Delete \(name)?",
            message: "The chore and its entire log history are deleted permanently.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.mutate { try self.store.deleteChoreType(chore) }
            self.reload()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentAfterDismissal(alert)
    }

    // MARK: - Backup: export and import

    /// Writes the whole store to a JSON file and hands it to the share sheet, which is
    /// how the file reaches the Files app (or AirDrop, or Mail).
    private func exportBackup() {
        do {
            let data = try store.exportBackupData()
            let url = try ChoreBackup.writeExportFile(data)
            let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = tableView
                popover.sourceRect = CGRect(x: tableView.bounds.midX,
                                            y: tableView.bounds.midY,
                                            width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            present(activity, animated: true)
        } catch {
            presentStoreError(error, title: "Couldn't export your backup")
        }
    }

    /// Writes the whole store to two CSV documents and hands them to the share sheet
    /// together — the human-readable companion to the JSON backup, deliberately not a
    /// restore path.
    private func exportCSV() {
        do {
            let urls = try store.exportCSVFiles()
            let activity = UIActivityViewController(activityItems: urls, applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = tableView
                popover.sourceRect = CGRect(x: tableView.bounds.midX,
                                            y: tableView.bounds.midY,
                                            width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            present(activity, animated: true)
        } catch {
            presentStoreError(error, title: "Couldn't export the CSV files")
        }
    }

    /// Opens the document picker for backup files. `asCopy` moves the picked file into
    /// the app's own temporary directory, so reading it needs no security-scoped access.
    private func importBackup() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        do {
            let data = try Data(contentsOf: url)
            // Decode and validate before anything is presented or replaced, so a damaged
            // or foreign file is refused with a reason instead of half-imported.
            let file = try ChoreBackup.decode(data)
            // The picker dismisses itself with an animation after handing over the URL;
            // presenting over that animation is rejected, so wait it out.
            presentWhenReady { self.confirmImport(data: data, file: file) }
        } catch {
            presentStoreError(error, title: "Couldn't read that file")
        }
    }

    /// Replacement is destructive, so the confirmation names both sides' counts before
    /// anything is deleted.
    private func confirmImport(data: Data, file: ChoreBackupFile) {
        let currentTypeCount = activeChores.count + archivedChores.count
        let currentEventCount = (try? store.fetch(ChoreEvent.fetchRequest()))?.count ?? 0
        let alert = UIAlertController(
            title: "Replace all data?",
            message: "Importing replaces your \(currentTypeCount) \(currentTypeCount == 1 ? "chore" : "chores") and \(currentEventCount) \(currentEventCount == 1 ? "entry" : "entries") with the backup's \(file.choreTypes.count) \(file.choreTypes.count == 1 ? "chore" : "chores") and \(file.choreEvents.count) \(file.choreEvents.count == 1 ? "entry" : "entries"). This can't be undone.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Import", style: .destructive) { [weak self] _ in
            self?.performImport(data)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentAfterDismissal(alert)
    }

    private func performImport(_ data: Data) {
        do {
            let restored = try store.importBackupData(data)
            reload()
            onChanges?()
            let types = restored.typeCount
            let events = restored.eventCount
            let alert = UIAlertController(
                title: "Backup imported",
                message: "Restored \(types) \(types == 1 ? "chore" : "chores") and \(events) \(events == 1 ? "entry" : "entries").",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            presentAfterDismissal(alert)
        } catch {
            presentStoreError(error, title: "Couldn't import this backup")
        }
    }

    // MARK: - Reset

    /// Erasing everything is destructive, so — like the import confirmation — it names both
    /// sides' counts before anything is deleted, and says up front that it cannot be undone.
    private func confirmReset() {
        let eventCount = (try? store.fetch(ChoreEvent.fetchRequest()))?.count ?? 0
        let typeCount = activeChores.count + archivedChores.count
        let alert = UIAlertController(
            title: "Reset all data?",
            message: "Deletes \(eventCount) \(eventCount == 1 ? "event" : "events") and \(typeCount) \(typeCount == 1 ? "chore type" : "chore types"). This can't be undone.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
            self?.performReset()
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        presentAfterDismissal(alert)
    }

    private func performReset() {
        do {
            try store.resetAllData()
            onChanges?()
            // The confirmation alert's dismissal is still in flight; close the sheet once
            // it has settled, so the home screen's empty state is what the user lands on.
            presentWhenReady { [weak self] in self?.dismissSheet() }
        } catch {
            presentStoreError(error, title: "Couldn't reset your data")
        }
    }

    // MARK: - Helpers

    /// Runs one edit, reports a failure, and lets the presenting screen know the list changed.
    private func mutate(_ change: () throws -> Void) {
        do {
            try change()
            onChanges?()
        } catch {
            presentStoreError(error)
        }
    }

    /// Presents after the current alert's dismissal has begun, so a second alert never collides
    /// with the first one's dismissal animation.
    private func presentAfterDismissal(_ alert: UIAlertController) {
        DispatchQueue.main.async { [weak self] in
            self?.present(alert, animated: true)
        }
    }

    /// Runs `action` once nothing is being presented any more, polling briefly while a
    /// dismissal animation (the document picker's, typically) is still in flight.
    private var presentRetryCount = 0

    private func presentWhenReady(action: @escaping () -> Void) {
        guard presentedViewController == nil else {
            guard presentRetryCount < 20 else {
                presentRetryCount = 0
                return
            }
            presentRetryCount += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.presentWhenReady(action: action)
            }
            return
        }
        presentRetryCount = 0
        action()
    }

    @objc private func dismissSheet() {
        dismiss(animated: true)
    }
}