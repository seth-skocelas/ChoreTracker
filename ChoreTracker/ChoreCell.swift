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

    private var noteTopConstraint: NSLayoutConstraint!
    private var noteBottomConstraint: NSLayoutConstraint!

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

        let guide = contentView.layoutMarginsGuide
        noteTopConstraint = noteLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4)
        noteBottomConstraint = noteLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)

        // Collapses the row to the name line when there is no note to show.
        let nameBottomConstraint = nameLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        nameBottomConstraint.priority = .defaultLow

        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: guide.topAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            elapsedLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor),
            elapsedLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            elapsedLabel.leadingAnchor.constraint(greaterThanOrEqualTo: nameLabel.trailingAnchor, constant: 12),
            nameBottomConstraint,
            noteLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            noteLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor)
        ])
    }

    func configureCell(choreType: ChoreType, recentEvent: ChoreEvent?) {
        nameLabel.text = choreType.name ?? "Untitled chore"
        elapsedLabel.text = recentEvent?.date.map { ($0 as Date).getElapsedInterval() } ?? "No Entries"

        let notes = recentEvent?.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        noteLabel.text = notes
        noteLabel.isHidden = notes.isEmpty
        noteTopConstraint.isActive = !notes.isEmpty
        noteBottomConstraint.isActive = !notes.isEmpty
    }
}
