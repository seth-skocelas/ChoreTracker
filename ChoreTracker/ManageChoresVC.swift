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
/// delete, and reorder chore types. Presented as a page sheet from the home screen.
///
/// Tapping a row opens an action sheet; "Edit" switches the list into reorder-and-delete mode;
/// archived types collect in their own section at the bottom.
final class ManageChoresVC: UITableViewController {

    private let store = ChoreStore.shared

    private var activeChores: [ChoreType] = []
    private var archivedChores: [ChoreType] = []
    private var editButton: UIBarButtonItem?

    /// Called after every successful edit, so the presenting screen can refresh while the sheet
    /// is still open.
    var onChanges: (() -> Void)?

    private let cellIdentifier = "ManageCell"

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
        archivedChores.isEmpty ? 1 : 2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Chores" : "Archived"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? activeChores.count : archivedChores.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellIdentifier, for: indexPath)
        let chore = chore(at: indexPath)

        var config = cell.defaultContentConfiguration()
        config.text = chore.name ?? "Untitled chore"
        config.secondaryText = detailText(for: chore)
        config.secondaryTextProperties.color = .secondaryLabel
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

    // MARK: - Editing mode: reorder and delete

    @objc private func toggleEditing() {
        let editing = !tableView.isEditing
        tableView.setEditing(editing, animated: true)
        editButton?.title = editing ? "Done" : "Edit"
    }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 0 && tableView.isEditing
    }

    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath,
                            to destinationIndexPath: IndexPath) {
        guard sourceIndexPath.section == 0, destinationIndexPath.section == 0 else { return }
        let moved = activeChores.remove(at: sourceIndexPath.row)
        activeChores.insert(moved, at: destinationIndexPath.row)
        mutate { try store.reorderChoreTypes(activeChores) }
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        .delete
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle,
                            forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        confirmDelete(chore(at: indexPath))
    }

    // MARK: - Row actions

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !tableView.isEditing else { return }
        presentRowActions(for: chore(at: indexPath))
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

    @objc private func dismissSheet() {
        dismiss(animated: true)
    }
}