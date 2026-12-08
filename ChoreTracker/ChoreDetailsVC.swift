//
//  ChoreDetailsVCViewController.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/4/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

class ChoreDetailsVC: UIViewController, UIPickerViewDataSource, UIPickerViewDelegate, UITextViewDelegate {

    @IBOutlet weak var scrollView: UIScrollView!
    @IBOutlet weak var contentStack: UIStackView!
    @IBOutlet weak var chorePicker: UIPickerView!
    @IBOutlet weak var datePicker: UIDatePicker!
    @IBOutlet weak var notes: UITextView!
    @IBOutlet weak var saveButton: UIButton!

    private let store = ChoreStore.shared

    var chores = [ChoreType]()
    var itemToEdit: ChoreEvent?
    var currentChoreType: ChoreType?

    override func viewDidLoad() {
        super.viewDidLoad()

        chorePicker.delegate = self
        chorePicker.dataSource = self
        notes.delegate = self

        applyNotesStyling()
        applyDynamicType()
        configureScrolling()
        observeAppearanceChanges()

        if let currentChoreType {
            chores.append(currentChoreType)
        } else if let type = itemToEdit?.choreType {
            chores.append(type)
            loadItemData()
        } else {
            getChores()
        }
    }

    /// The content used to ride on a `UIView.bindToKeyboard()` frame hack that moved the whole
    /// view up by the keyboard's delta — which the simulator keyboard broke and which pushed the
    /// top of the form off screen on short devices. The keyboard layout guide resizes the scroll
    /// view instead, so content above the keyboard stays visible and anything taller scrolls.
    ///
    /// The content guide constraints are built here rather than in the storyboard: Interface
    /// Builder cannot express a constraint whose second item is a scroll view's content guide, and
    /// a hand-written one crashes at nib decode in `NSLayoutConstraint initWithCoder:`.
    private func configureScrolling() {
        view.keyboardLayoutGuide.usesBottomSafeArea = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.alwaysBounceVertical = true

        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor,
                                              constant: Theme.Spacing.md),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor,
                                                 constant: Theme.Spacing.md),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            // Tall enough to fill the screen, so the notes box (the one view with a low vertical
            // hugging priority) absorbs the spare height instead of leaving a gap under Save.
            contentStack.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
    }

    /// The notes box uses semantic colours. `CALayer.borderColor` is a static `CGColor` snapshot,
    /// so the separator is resolved against the current trait collection and refreshed when the
    /// appearance changes.
    private func applyNotesStyling() {
        notes.backgroundColor = .secondarySystemBackground
        notes.layer.borderWidth = 1
        notes.layer.borderColor = UIColor.separator.resolvedColor(with: notes.traitCollection).cgColor
        notes.layer.cornerRadius = Theme.CornerRadius.control
    }

    /// Storyboard labels and buttons opt into the text styles, and an explicitly built font would
    /// not. Setting the flag here covers both, so the form grows with the user's text size.
    private func applyDynamicType() {
        for view in contentStack.arrangedSubviews {
            if let label = view as? UILabel {
                label.adjustsFontForContentSizeCategory = true
            } else if let button = view as? UIButton {
                button.titleLabel?.adjustsFontForContentSizeCategory = true
            }
        }
        notes.font = Typography.body
        notes.adjustsFontForContentSizeCategory = true

        // The stack fills the scroll view, and the notes box is the one view meant to absorb the
        // height left over between the pickers and the Save button.
        notes.setContentHuggingPriority(.defaultLow, for: .vertical)
        notes.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    }

    /// The notes border is a static `CGColor`, so it is refreshed when the appearance flips.
    /// `traitCollectionDidChange` is deprecated on the iOS 17 target; this is its replacement.
    private func observeAppearanceChanges() {
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (vc: ChoreDetailsVC, _) in
            vc.applyNotesStyling()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        notes.isScrollEnabled = false
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Dispose of any resources that can be recreated.
    }

    // MARK: - Picker

    func numberOfComponents(in pickerView: UIPickerView) -> Int {
        1
    }

    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        chores.count
    }

    func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
        chores[row].name
    }

    /// The type currently selected in the picker, nil when the list is empty.
    private func selectedChoreType() -> ChoreType? {
        let row = chorePicker.selectedRow(inComponent: 0)
        guard chores.indices.contains(row) else { return chores.first }
        return chores[row]
    }

    // MARK: - Loading

    func getChores() {
        let fetchRequest: NSFetchRequest<ChoreType> = ChoreType.fetchRequest()
        fetchRequest.sortDescriptors = [NSSortDescriptor(key: "name", ascending: true)]

        do {
            chores = try store.fetch(fetchRequest)
            chorePicker.reloadAllComponents()
        } catch {
            presentStoreError(error)
        }
    }

    func loadItemData() {
        guard let chore = itemToEdit else { return }

        if let date = chore.date as Date? {
            datePicker.date = date
        }
        notes.text = chore.notes

        if let type = chore.choreType,
           let index = chores.firstIndex(where: { $0 === type }) {
            chorePicker.selectRow(index, inComponent: 0, animated: false)
        }
    }

    // MARK: - Saving

    @IBAction func savePressed(_ sender: UIButton) {
        guard let chosenType = selectedChoreType() else {
            let alert = UIAlertController(
                title: "No chore to log",
                message: "Add a chore from the home list first, then log it here.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        let chore = itemToEdit ?? ChoreEvent(context: store.viewContext)
        let previousType = chore.choreType
        chore.choreType = chosenType
        chore.date = datePicker.date as NSDate
        chore.notes = notes.text?.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            try store.save()
            // The type this event used to belong to may have just lost its most recent entry.
            if let previousType, previousType !== chosenType {
                try store.refreshMostRecent(for: previousType)
            }
            try store.refreshMostRecent(for: chosenType)
        } catch {
            presentStoreError(error)
            return
        }

        _ = navigationController?.popViewController(animated: true)
    }

    @IBAction func deleteChore(_ sender: UIBarButtonItem) {
        guard let itemToDelete = itemToEdit else {
            _ = navigationController?.popViewController(animated: true)
            return
        }

        do {
            try store.delete(event: itemToDelete)
        } catch {
            presentStoreError(error)
            return
        }

        _ = navigationController?.popViewController(animated: true)
    }

    // MARK: - Notes

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if text == "\n" {
            textView.resignFirstResponder()
            return false
        }
        return true
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        // The guide shrinks the scroll view as the keyboard rises; bring Save back into sight so
        // the form can be submitted without hunting for it.
        scrollView.scrollRectToVisible(saveButton.frame, animated: true)
    }

}
