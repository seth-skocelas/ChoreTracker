//
//  ChoreDetailsVCViewController.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/4/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

/// The add/edit entry form, presented as a page sheet from every entry point (home "+", home
/// long-press, the chore history's "+" and row taps, and the quick action) rather than pushed as
/// a full screen.
///
/// The form is notes-first: logging a chore is one tap from the home list, so the editor's job
/// is mostly "add a note, or fix the date" — the notes box sits at the top where the eye lands.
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

    /// Called after a successful save or delete, so the presenting screen can refresh while the
    /// sheet is still open (a sheet does not re-trigger the presenter's appearance callbacks).
    var onChanges: (() -> Void)?

    /// Called after the sheet has dismissed, with the deleted event's snapshot, so the presenter
    /// can offer undo where the user lands.
    var onEventDeleted: ((ChoreStore.EventSnapshot) -> Void)?

    /// Called once the sheet has fully dismissed, whatever the reason (Done, save, delete). A
    /// sheet does not re-trigger the presenter's appearance callbacks, so the presenter uses this
    /// to reset any state it set while opening the editor.
    var onDismiss: (() -> Void)?

    /// Keeps the line being typed visible while the notes box is being edited (see
    /// `configureScrolling`).
    private var keyboardObserver: NSObjectProtocol?
    private var keyboardHideObserver: NSObjectProtocol?

    /// The scroll view's bottom edge. The keyboard layout guide does not track inside the sheet
    /// presentation, so this is driven from the keyboard frames directly (see
    /// `adjustBottomForKeyboard`).
    private var scrollViewBottom: NSLayoutConstraint!

    override func viewDidLoad() {
        super.viewDidLoad()

        chorePicker.delegate = self
        chorePicker.dataSource = self
        notes.delegate = self
        // The visible "Notes:" label is read as its own element; the box itself needs the
        // same words so VoiceOver announces what it is before the user types into it.
        notes.accessibilityLabel = "Notes"

        applyNotesStyling()
        applyDynamicType()
        configureNavigationBar()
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

    deinit {
        if let keyboardObserver {
            NotificationCenter.default.removeObserver(keyboardObserver)
        }
        if let keyboardHideObserver {
            NotificationCenter.default.removeObserver(keyboardHideObserver)
        }
    }

    /// A sheet has no back button to fall back on, so the bar gets an explicit Done; the trash
    /// only makes sense when there is an entry to delete.
    private func configureNavigationBar() {
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done,
                                                           target: self,
                                                           action: #selector(dismissSheet))
        navigationItem.rightBarButtonItem?.isHidden = itemToEdit == nil
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Delete entry"
    }

    @objc private func dismissSheet() {
        dismiss(animated: true)
    }

    /// The content used to ride on a `UIView.bindToKeyboard()` frame hack that moved the whole
    /// view up by the keyboard's delta — which the simulator keyboard broke and which pushed the
    /// top of the form off screen on short devices. The scroll view's bottom is instead lifted to
    /// the keyboard's top edge, so content above the keyboard stays visible and anything taller
    /// scrolls.
    ///
    /// The content guide constraints are built here rather than in the storyboard: Interface
    /// Builder cannot express a constraint whose second item is a scroll view's content guide, and
    /// a hand-written one crashes at nib decode in `NSLayoutConstraint initWithCoder:`.
    private func configureScrolling() {
        scrollView.keyboardDismissMode = .interactive
        scrollView.alwaysBounceVertical = true

        // The keyboard layout guide does not track the keyboard inside this sheet presentation,
        // so the bottom is a plain constraint whose constant `adjustBottomForKeyboard` drives
        // from the keyboard notification frames — the classic pattern, reliable in every
        // presentation context.
        scrollViewBottom = scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor,
                                              constant: Theme.Spacing.md),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor,
                                                 constant: -Theme.Spacing.md),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            // Tall enough to fill the screen, so the notes box (the one view with a low vertical
            // hugging priority) absorbs the spare height instead of leaving a gap under Save.
            // The padding the stack carries (top + bottom margins) is subtracted, otherwise the
            // stretched content ends up 2x the padding taller than the frame and Save rests 16 pt
            // below the fold.
            contentStack.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor,
                                                 constant: -2 * Theme.Spacing.md),
            scrollViewBottom,
        ])

        // The form is taller than the keyboard-adjusted viewport, so something has to give while
        // the notes box is being edited — the line being typed wins over the Save button. Re-scroll
        // when the keyboard finishes rising, and again on every layout pass while it is up
        // (`viewDidLayoutSubviews`): the sheet growing and the bottom constraint animating each
        // trigger passes that can otherwise push the typing line out of sight.
        keyboardObserver = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.adjustBottomForKeyboard(note)
            self?.scrollTypingLineIntoView(animated: true)
        }
        keyboardHideObserver = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main
        ) { [weak self] note in
            self?.adjustBottomForKeyboard(note)
        }
    }

    /// Lifts the scroll view's bottom to the keyboard's top edge, animated in step with the
    /// keyboard. With the keyboard away the frame sits below the view, which lifts nothing.
    /// Notifications that arrive while the sheet is dismissing carry transition frames — skip
    /// them instead of computing a lift from garbage.
    private func adjustBottomForKeyboard(_ notification: Notification) {
        guard let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              view.bounds.height > 0,
              view.window != nil, !isBeingDismissed else { return }
        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        let keyboardInView = view.convert(endFrame, from: nil)
        let safeBottom = view.bounds.maxY - view.safeAreaInsets.bottom
        let lift = max(0, safeBottom - keyboardInView.minY)
        let target = -lift
        guard scrollViewBottom.constant != target else { return }

        UIView.animate(withDuration: duration,
                       delay: 0,
                       options: [.beginFromCurrentState]) {
            self.scrollViewBottom.constant = target
            self.view.layoutIfNeeded()
        }
    }

    /// Keeps the line being typed visible, but only while the notes box is the first responder —
    /// the date picker and chore picker do not raise the keyboard, and yanking the content around
    /// during ordinary scrolling would be worse than the gap.
    ///
    /// The caret, not the Save button, is the scroll target. The form is taller than the
    /// keyboard-adjusted viewport, and scrolling Save up used to push the top of the notes box —
    /// including the line the user is reading — out from under the bar. Notes are single-line by
    /// design (the delegate rejects newlines), so the caret always marks the typed line, and Save
    /// returns when the keyboard is dismissed and the viewport grows back.
    private func scrollTypingLineIntoView(animated: Bool) {
        guard notes.isFirstResponder, scrollView.window != nil,
              let range = notes.selectedTextRange else { return }
        // A small margin so the caret line never sits flush against the visible edge.
        let line = notes.caretRect(for: range.end).insetBy(dx: -4, dy: -6)
        scrollView.scrollRectToVisible(scrollView.convert(line, from: notes), animated: animated)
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

    /// Safety net for the keyboard re-scroll: the sheet growing and the keyboard guide
    /// updating each trigger further layout passes after `keyboardDidShow` has fired, which
    /// can push the typing line out of sight. While the notes box is being edited, keep the
    /// caret line in the visible area on every pass; manual scrolling triggers no layout pass,
    /// so this never fights the user.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollTypingLineIntoView(animated: false)
    }

    /// Fires once as the sheet slides away, so the presenter can reset state it set on open.
    /// `isBeingDismissed` keeps a transient overlay (like the delete confirmation) from counting.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed {
            onDismiss?()
        }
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

        // A legacy event can have no date (the pre-Phase-0 bug fabricated them); the picker then
        // keeps its default of "now" and saving gives the event a real date instead of crashing.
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

        do {
            // The store owns `mostRecent` re-derivation; the editor only supplies the inputs.
            try store.save(event: itemToEdit,
                           type: chosenType,
                           date: datePicker.date,
                           notes: notes.text)
            onChanges?()
        } catch {
            presentStoreError(error)
            return
        }

        dismiss(animated: true)
    }

    // MARK: - Deleting

    @IBAction func deleteChore(_ sender: UIBarButtonItem) {
        guard let itemToDelete = itemToEdit else {
            dismiss(animated: true)
            return
        }

        let alert = UIAlertController(
            title: "Delete this entry?",
            message: "You can undo right after deleting.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            self?.deleteConfirmed(itemToDelete)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    /// Deletes after confirmation and hands the snapshot to the presenter as undo once the sheet
    /// is gone, so the banner appears where the user lands.
    private func deleteConfirmed(_ event: ChoreEvent) {
        let snapshot: ChoreStore.EventSnapshot?
        do {
            snapshot = try store.deleteWithSnapshot(event: event)
            onChanges?()
        } catch {
            presentStoreError(error)
            return
        }
        dismiss(animated: true) { [weak self] in
            if let snapshot {
                self?.onEventDeleted?(snapshot)
            }
        }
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
        // The guide shrinks the scroll view as the keyboard rises; keep the line being typed in
        // sight (see `scrollTypingLineIntoView`).
        scrollTypingLineIntoView(animated: true)
    }

}

// MARK: - Sheet presentation

extension UIViewController {

    /// Presents the add/edit entry form as a page sheet with a medium/large detent pair, wrapped
    /// in its own navigation controller so the form keeps its bar (Done, title, trash).
    ///
    /// - Parameters:
    ///   - event: the entry to edit; nil adds a new one.
    ///   - choreType: scopes the picker to one chore when adding from a detail screen.
    ///   - onChanges: called after a successful save or delete, for the presenter's refresh.
    ///   - onEventDeleted: called after dismissal with the deleted snapshot, for an undo banner.
    ///   - onDismiss: called once the sheet has fully dismissed, for resetting presenter state.
    func presentChoreEditor(event: ChoreEvent? = nil,
                            choreType: ChoreType? = nil,
                            onChanges: (() -> Void)? = nil,
                            onEventDeleted: ((ChoreStore.EventSnapshot) -> Void)? = nil,
                            onDismiss: (() -> Void)? = nil) {
        guard let editor = UIStoryboard(name: "Main", bundle: nil)
            .instantiateViewController(withIdentifier: "aeChore") as? ChoreDetailsVC else { return }
        editor.itemToEdit = event
        editor.currentChoreType = choreType
        editor.onChanges = onChanges
        editor.onEventDeleted = onEventDeleted
        editor.onDismiss = onDismiss

        let nav = UINavigationController(rootViewController: editor)
        nav.modalPresentationStyle = .pageSheet
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            // The form is tall enough that at the medium detent the date picker and Save sit
            // below the fold; Save is the form's primary action, so open at the large detent and
            // let a downward drag peek at the medium one.
            sheet.selectedDetentIdentifier = .large
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

}
