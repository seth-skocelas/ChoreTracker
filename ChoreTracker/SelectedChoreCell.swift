//
//  SelectedChoreCell.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/30/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit

/// One logged event for the selected chore. This screen is already titled with the chore name,
/// so the row leads with when it happened and puts the absolute date on the trailing edge.
class SelectedChoreCell: UITableViewCell {

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private let whenLabel = UILabel()
    private let dayLabel = UILabel()
    private let noteLabel = UILabel()

    private var noteTopConstraint: NSLayoutConstraint!
    private var noteBottomConstraint: NSLayoutConstraint!

    override func awakeFromNib() {
        super.awakeFromNib()

        whenLabel.font = .preferredFont(forTextStyle: .headline)
        whenLabel.textColor = .label
        dayLabel.font = .preferredFont(forTextStyle: .subheadline)
        dayLabel.textColor = .secondaryLabel
        dayLabel.textAlignment = .right
        noteLabel.font = .preferredFont(forTextStyle: .subheadline)
        noteLabel.textColor = .secondaryLabel

        for label in [whenLabel, dayLabel, noteLabel] {
            label.numberOfLines = 1
            label.adjustsFontForContentSizeCategory = true
            label.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(label)
        }

        let guide = contentView.layoutMarginsGuide
        noteTopConstraint = noteLabel.topAnchor.constraint(equalTo: whenLabel.bottomAnchor, constant: 4)
        noteBottomConstraint = noteLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)

        // Collapses the row to the "when" line when there is no note to show.
        let whenBottomConstraint = whenLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        whenBottomConstraint.priority = .defaultLow

        NSLayoutConstraint.activate([
            whenLabel.topAnchor.constraint(equalTo: guide.topAnchor),
            whenLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            dayLabel.firstBaselineAnchor.constraint(equalTo: whenLabel.firstBaselineAnchor),
            dayLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            dayLabel.leadingAnchor.constraint(greaterThanOrEqualTo: whenLabel.trailingAnchor, constant: 12),
            whenBottomConstraint,
            noteLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            noteLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor)
        ])
    }

    func configureCell(chore: ChoreEvent) {
        if let date = chore.date as Date? {
            whenLabel.text = date.getElapsedInterval()
            dayLabel.text = Self.dayFormatter.string(from: date)
        } else {
            whenLabel.text = "No date"
            dayLabel.text = ""
        }

        let notes = chore.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        noteLabel.text = notes
        noteLabel.isHidden = notes.isEmpty
        noteTopConstraint.isActive = !notes.isEmpty
        noteBottomConstraint.isActive = !notes.isEmpty
    }
}
