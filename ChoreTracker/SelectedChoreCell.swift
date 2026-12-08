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

    /// Same stacking rule as `ChoreCell`: one shared line, stacked from the accessibility sizes on.
    private var inlineBaseline: NSLayoutConstraint!
    private var inlineGap: NSLayoutConstraint!
    private var stackedGap: NSLayoutConstraint!
    private var noteTopFromWhen: NSLayoutConstraint!
    private var noteTopFromDay: NSLayoutConstraint!
    private var whenBottom: NSLayoutConstraint!
    private var dayBottom: NSLayoutConstraint!
    private var noteBottom: NSLayoutConstraint!
    private var contentSizeRegistration: UITraitChangeRegistration?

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

        whenLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        dayLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let guide = contentView.layoutMarginsGuide

        inlineBaseline = dayLabel.firstBaselineAnchor.constraint(equalTo: whenLabel.firstBaselineAnchor)
        inlineGap = dayLabel.leadingAnchor.constraint(greaterThanOrEqualTo: whenLabel.trailingAnchor,
                                                     constant: 12)
        stackedGap = dayLabel.topAnchor.constraint(equalTo: whenLabel.bottomAnchor, constant: 2)
        noteTopFromWhen = noteLabel.topAnchor.constraint(equalTo: whenLabel.bottomAnchor, constant: 4)
        noteTopFromDay = noteLabel.topAnchor.constraint(equalTo: dayLabel.bottomAnchor, constant: 4)

        whenBottom = whenLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        whenBottom.priority = .defaultLow
        dayBottom = dayLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        dayBottom.priority = .defaultLow
        noteBottom = noteLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        noteBottom.priority = .defaultLow

        NSLayoutConstraint.activate([
            whenLabel.topAnchor.constraint(equalTo: guide.topAnchor),
            whenLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            dayLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            noteLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            noteLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor)
        ])

        applyLayout()

        contentSizeRegistration = registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: SelectedChoreCell, _) in
            cell.applyLayout()
        }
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
        applyLayout()
    }

    private func applyLayout() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory

        inlineBaseline.isActive = !stacked
        inlineGap.isActive = !stacked
        stackedGap.isActive = stacked

        let hasNote = !noteLabel.isHidden
        noteTopFromWhen.isActive = hasNote && !stacked
        noteTopFromDay.isActive = hasNote && stacked
        noteBottom.isActive = hasNote
        whenBottom.isActive = !hasNote && !stacked
        dayBottom.isActive = !hasNote && stacked
    }
}
