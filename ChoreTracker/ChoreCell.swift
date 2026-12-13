//
//  ChoreCell.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/3/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit

/// Home-list row: the chore name, a due-status chip, how long ago it was last done, an optional
/// one-line note preview, and a one-tap Done button.
///
/// Built in code with semantic colors and Dynamic Type so the row is readable in light and dark
/// mode and at accessibility sizes. Everything stacks vertically — the name owns the top line, the
/// chip and elapsed time share the line below — so the row grows with its content instead of
/// squeezing two labels onto one line. From the accessibility sizes on, the chore name wraps,
/// and the chip and elapsed time stack too (the rule `SelectedChoreCell` uses), wrapping rather
/// than truncating. The table uses `UITableView.automaticDimension`.
class ChoreCell: UITableViewCell {

    private let nameLabel = UILabel()
    private let chipContainer = UIView()
    private let chipLabel = UILabel()
    private let elapsedLabel = UILabel()
    private let noteLabel = UILabel()
    private let metaStack = UIStackView()
    private let doneButton = UIButton(type: .system)

    /// Wired by the table view controller for each configuration.
    var onDone: (() -> Void)?
    var onLongPress: (() -> Void)?

    /// Only the showing line owns the bottom of the row; both are low priority so the row height
    /// still comes from the content.
    private var noteBottom: NSLayoutConstraint!
    private var metaBottom: NSLayoutConstraint!
    private var contentSizeRegistration: UITraitChangeRegistration?

    override func awakeFromNib() {
        super.awakeFromNib()

        nameLabel.font = .preferredFont(forTextStyle: .headline)
        nameLabel.textColor = .label
        nameLabel.numberOfLines = 1
        nameLabel.adjustsFontForContentSizeCategory = true

        chipLabel.font = .preferredFont(forTextStyle: .footnote)
        chipLabel.adjustsFontForContentSizeCategory = true
        chipContainer.layer.masksToBounds = true
        chipContainer.isHidden = true
        chipContainer.addSubview(chipLabel)

        elapsedLabel.font = .preferredFont(forTextStyle: .subheadline)
        elapsedLabel.textColor = .secondaryLabel
        elapsedLabel.numberOfLines = 1
        elapsedLabel.adjustsFontForContentSizeCategory = true
        // The chip keeps its full text; a squeezed elapsed time truncates first.
        elapsedLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        noteLabel.font = .preferredFont(forTextStyle: .subheadline)
        noteLabel.textColor = .secondaryLabel
        noteLabel.numberOfLines = 1
        noteLabel.adjustsFontForContentSizeCategory = true

        for view in [nameLabel, chipLabel, elapsedLabel, noteLabel, chipContainer] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }

        metaStack.axis = .horizontal
        metaStack.spacing = Theme.Spacing.sm
        metaStack.alignment = .center
        metaStack.translatesAutoresizingMaskIntoConstraints = false
        metaStack.addArrangedSubview(chipContainer)
        metaStack.addArrangedSubview(elapsedLabel)

        doneButton.tintColor = Theme.done
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 22, weight: .regular)
        doneButton.setImage(UIImage(systemName: "checkmark.circle", withConfiguration: symbolConfig), for: .normal)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        doneButton.translatesAutoresizingMaskIntoConstraints = false

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.5
        contentView.addGestureRecognizer(longPress)

        contentView.addSubview(nameLabel)
        contentView.addSubview(doneButton)
        contentView.addSubview(metaStack)
        contentView.addSubview(noteLabel)

        let guide = contentView.layoutMarginsGuide

        NSLayoutConstraint.activate([
            // The chip is a capsule around its text; the corner radius tracks the height in
            // `layoutSubviews` so it stays a capsule at every Dynamic Type size.
            chipLabel.leadingAnchor.constraint(equalTo: chipContainer.leadingAnchor, constant: Theme.Spacing.sm),
            chipLabel.trailingAnchor.constraint(equalTo: chipContainer.trailingAnchor, constant: -Theme.Spacing.sm),
            chipLabel.topAnchor.constraint(equalTo: chipContainer.topAnchor, constant: Theme.Spacing.xs),
            chipLabel.bottomAnchor.constraint(equalTo: chipContainer.bottomAnchor, constant: -Theme.Spacing.xs),

            nameLabel.topAnchor.constraint(equalTo: guide.topAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: doneButton.leadingAnchor, constant: -Theme.Spacing.sm),

            // A 44pt target keeps the one-tap Done comfortable at any text size.
            doneButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            doneButton.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            doneButton.widthAnchor.constraint(equalToConstant: 44),
            doneButton.heightAnchor.constraint(equalToConstant: 44),

            metaStack.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: Theme.Spacing.xs),
            metaStack.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            metaStack.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor),

            noteLabel.topAnchor.constraint(equalTo: metaStack.bottomAnchor, constant: Theme.Spacing.xs),
            noteLabel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            noteLabel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
        ])

        noteBottom = noteLabel.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        noteBottom.priority = .defaultLow
        metaBottom = metaStack.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        metaBottom.priority = .defaultLow

        applyContentSizeLayout()

        contentSizeRegistration = registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: ChoreCell, _) in
            cell.applyContentSizeLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The capsule tracks the chip's height, whatever Dynamic Type size is active.
        chipContainer.layer.cornerRadius = chipContainer.bounds.height / 2
    }

    /// The accessibility-size layout the other rows use: from the accessibility sizes on the
    /// chore name wraps instead of truncating, and the chip and elapsed time — which share one
    /// line at regular sizes, the elapsed time yielding when squeezed — stack, with the elapsed
    /// time wrapping rather than truncating.
    private func applyContentSizeLayout() {
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        nameLabel.numberOfLines = stacked ? 0 : 1
        metaStack.axis = stacked ? .vertical : .horizontal
        metaStack.alignment = stacked ? .leading : .center
        elapsedLabel.numberOfLines = stacked ? 0 : 1
    }

    func configureCell(choreType: ChoreType,
                       recentEvent: ChoreEvent?,
                       status: ChoreStatus) {
        let name = choreType.name ?? "Untitled chore"
        nameLabel.text = name
        elapsedLabel.text = recentEvent?.date.map { ($0 as Date).getElapsedInterval() } ?? "No Entries"

        let notes = recentEvent?.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        noteLabel.text = notes
        noteLabel.isHidden = notes.isEmpty

        applyStatus(status)

        doneButton.accessibilityLabel = "Mark \(name) done"

        let hasNote = !noteLabel.isHidden
        noteBottom.isActive = hasNote
        metaBottom.isActive = !hasNote
    }

    /// Colors the chip from the status — overdue red, due today orange, upcoming in the app tint —
    /// and hides it when there is nothing due. VoiceOver hears the full phrase ("overdue by 3
    /// days"), not the chip's abbreviation.
    private func applyStatus(_ status: ChoreStatus) {
        guard let chipText = status.chipText else {
            chipContainer.isHidden = true
            chipLabel.text = nil
            chipLabel.accessibilityLabel = nil
            return
        }
        let color: UIColor
        switch status.dueStatus {
        case .overdue: color = Theme.overdue
        case .dueToday: color = Theme.dueToday
        case .upcoming, .neverLogged, .noSchedule: color = Theme.accent
        }
        chipLabel.text = chipText
        chipLabel.textColor = color
        chipContainer.backgroundColor = color.withAlphaComponent(0.15)
        chipContainer.isHidden = false
        chipLabel.accessibilityLabel = status.dueStatus.voiceOverPhrase
    }

    @objc private func doneTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onDone?()
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        // A press that starts on the Done button belongs to the button, not the row.
        guard !doneButton.frame.contains(gesture.location(in: contentView)) else { return }
        onLongPress?()
    }
}