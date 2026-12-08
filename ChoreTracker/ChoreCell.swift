//
//  ChoreCell.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/3/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit

/// Home-list row: the chore name, how long ago it was last done, and a one-line note preview.
///
/// Built in code with semantic colors and Dynamic Type so the row is readable in light and dark
/// mode and at accessibility sizes. Row height comes from the labels, so the table uses
/// `UITableView.automaticDimension` instead of a fixed 150pt.
class ChoreCell: UITableViewCell {

    private let nameLabel = UILabel()
    private let elapsedLabel = UILabel()
    private let noteLabel = UILabel()

    /// Name and elapsed time share one baseline until the text is large enough that the trailing
    /// label crushes the name to "Dis…" — from the accessibility sizes the row stacks instead.
    /// Each variant is its own constraint, so exactly one layout is active at a time.
    private var inlineBaseline: NSLayoutConstraint!
    private var inlineGap: NSLayoutConstraint!
    private var stackedGap: NSLayoutConstraint!
    private var noteTopFromName: NSLayoutConstraint!
    private var noteTopFromElapsed: NSLayoutConstraint!
    private var nameBottom: NSLayoutConstraint!
    private var elapsedBottom: NSLayoutConstraint!
    private var noteBottom: NSLayoutConstraint!
    private var contentSizeRegistration: UITraitChangeRegistration?

    override func awakeFromNib() {
        super.awakeFromNib()

        nameLabel.font = .preferredFont(forTextStyle: .headline)
        nameLabel.textColor = .label
        elapsedLabel.font = .preferredFont(forTextStyle: .subheadline)
        elapsedLabel.textColor = .secondaryLabel
        elapsedLabel.textAlignment = .right
        noteLabel.font = .preferredFont(forTextStyle: .subheadline)
        noteLabel.textColor = .secondaryLabel

        for label in [nameLabel, elapsedLabel, noteLabel] {
            label.numberOfLines = 1
            label.adjustsFontForContentSizeCategory = true
            label.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(label)
        }

        // On the shared line the name wins: an unreadable time is a smaller loss than a
        // truncated chore.
        nameLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        elapsedLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let guide = contentView.layoutMarginsGuide

        inlineBaseline = elapsedLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor)
        inlineGap = elapsedLabel.leadingAnchor.constraint(greaterThanOrEqualTo: nameLabel.trailingAnchor,
                                                         constant: 12)
        stackedGap = elapsedLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2)
        noteTopFromName = noteLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4)
        noteTopFromElapsed = noteLabel.topAnchor.constraint(equalTo: elapsedLabel.bottomAnchor, constant: 4)

        // Only one view owns the bottom of the row; all three are low priority so the row height
        // still comes from the content.
        nameBottom = nameLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        nameBottom.priority = .defaultLow
        elapsedBottom = elapsedLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        elapsedBottom.priority = .defaultLow
        noteBottom = noteLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        noteBottom.priority = .defaultLow

        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: guide.topAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            elapsedLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            noteLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            noteLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor)
        ])

        applyLayout()

        // `traitCollectionDidChange` is deprecated on the iOS 17 target; this is its replacement.
        contentSizeRegistration = registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: ChoreCell, _) in
            cell.applyLayout()
        }
    }

    func configureCell(choreType: ChoreType, recentEvent: ChoreEvent?) {
        nameLabel.text = choreType.name ?? "Untitled chore"
        elapsedLabel.text = recentEvent?.date.map { ($0 as Date).getElapsedInterval() } ?? "No Entries"

        let notes = recentEvent?.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        noteLabel.text = notes
        noteLabel.isHidden = notes.isEmpty
        applyLayout()
    }

    private func applyLayout() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory

        inlineBaseline.isActive = !stacked
        inlineGap.isActive = !stacked
        stackedGap.isActive = stacked

        let hasNote = !noteLabel.isHidden
        noteTopFromName.isActive = hasNote && !stacked
        noteTopFromElapsed.isActive = hasNote && stacked
        noteBottom.isActive = hasNote
        nameBottom.isActive = !hasNote && !stacked
        elapsedBottom.isActive = !hasNote && stacked
    }
}
