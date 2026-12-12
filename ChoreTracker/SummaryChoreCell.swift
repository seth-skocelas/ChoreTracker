//
//  SummaryChoreCell.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/11/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import UIKit

/// One chore's line in the summary list: the name with its completion count on the same
/// baseline, and a meta line below carrying the share, the streak, and the last completion.
///
/// Built in code with semantic colors and Dynamic Type like the other rows. The count is short
/// and yields to the name when squeezed; from the accessibility sizes on, the count stacks
/// under the name instead of fighting it for the line — the same rule `SelectedChoreCell` uses.
class SummaryChoreCell: UITableViewCell {

    private let nameLabel = UILabel()
    private let countLabel = UILabel()
    private let metaLabel = UILabel()

    private var inlineBaseline: NSLayoutConstraint!
    private var inlineGap: NSLayoutConstraint!
    private var stackedGap: NSLayoutConstraint!
    private var metaTopFromName: NSLayoutConstraint!
    private var metaTopFromCount: NSLayoutConstraint!
    private var nameBottom: NSLayoutConstraint!
    private var countBottom: NSLayoutConstraint!
    private var metaBottom: NSLayoutConstraint!
    private var contentSizeRegistration: UITraitChangeRegistration?

    /// Programmatic registration never calls `awakeFromNib` (there is no storyboard prototype),
    /// so the row is built from the designated initializer — and from `init(coder:)` too, in
    /// case the cell is ever loaded from a nib.
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        buildRow()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildRow()
    }

    private func buildRow() {

        nameLabel.font = .preferredFont(forTextStyle: .headline)
        nameLabel.textColor = .label
        countLabel.font = .preferredFont(forTextStyle: .subheadline)
        countLabel.textColor = .secondaryLabel
        countLabel.textAlignment = .right
        metaLabel.font = .preferredFont(forTextStyle: .footnote)
        metaLabel.textColor = .secondaryLabel
        metaLabel.numberOfLines = 0

        for label in [nameLabel, countLabel, metaLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(label)
        }
        nameLabel.numberOfLines = 1
        countLabel.numberOfLines = 1

        // The name keeps its full text; the count truncates first when the line is squeezed.
        nameLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let guide = contentView.layoutMarginsGuide

        inlineBaseline = countLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor)
        inlineGap = countLabel.leadingAnchor.constraint(greaterThanOrEqualTo: nameLabel.trailingAnchor,
                                                        constant: Theme.Spacing.sm)
        stackedGap = countLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: Theme.Spacing.xs)
        metaTopFromName = metaLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor,
                                                         constant: Theme.Spacing.xs)
        metaTopFromCount = metaLabel.topAnchor.constraint(equalTo: countLabel.bottomAnchor,
                                                          constant: Theme.Spacing.xs)

        nameBottom = nameLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        nameBottom.priority = .defaultLow
        countBottom = countLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        countBottom.priority = .defaultLow
        metaBottom = metaLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        metaBottom.priority = .defaultLow

        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: guide.topAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            countLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            metaLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            metaLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor)
        ])

        applyLayout()

        contentSizeRegistration = registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: SummaryChoreCell, _) in
            cell.applyLayout()
        }
    }

    func configure(with row: ChoreSummaryRow) {
        nameLabel.text = row.choreType.name ?? "Untitled chore"
        countLabel.text = "\(row.count)"

        let percent = Int((row.share * 100).rounded())
        var meta = "\(percent)% of completions"
        if let streak = row.streak {
            if streak.current > 0 {
                meta += streak.current == 1
                    ? " · 1 in a row"
                    : " · \(streak.current) in a row (best \(streak.best))"
            } else if streak.best > 0 {
                meta += " · best streak \(streak.best)"
            }
        }
        if let lastDone = row.lastDone {
            meta += " · last done \(lastDone.getElapsedInterval())"
        }
        metaLabel.text = meta

        // VoiceOver hears the whole line as one phrase rather than three separate labels.
        accessibilityLabel = "\(nameLabel.text ?? ""), \(countLabel.text ?? "") completions, \(meta)"
        applyLayout()
    }

    private func applyLayout() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory

        inlineBaseline.isActive = !stacked
        inlineGap.isActive = !stacked
        stackedGap.isActive = stacked

        let hasMeta = !(metaLabel.text ?? "").isEmpty
        metaTopFromName.isActive = hasMeta && !stacked
        metaTopFromCount.isActive = hasMeta && stacked
        metaBottom.isActive = hasMeta
        nameBottom.isActive = !hasMeta && !stacked
        countBottom.isActive = !hasMeta && stacked
    }
}