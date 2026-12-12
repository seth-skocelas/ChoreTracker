//
//  SummaryVC.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/22/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit
import CoreData

/// The insight screen: how much was done this week or this month, per-chore share, streaks,
/// and a bar chart of completions per chore.
///
/// Revived in Phase 4 — the 2016 version of this file was dead code (never in the app target's
/// Sources phase, no entry point). The screen is built entirely in code and pushed from the
/// home screen's chart button. All of the math lives in `SummaryStats`; this screen fetches,
/// lays out, and renders.
final class SummaryVC: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private static let periodKey = "SummaryVC.period"

    private let store = ChoreStore.shared

    private let segment = UISegmentedControl(items: SummaryPeriod.allCases.map { $0.title })
    private let tableView = UITableView(frame: .zero, style: .plain)

    private var period: SummaryPeriod = .week {
        didSet { UserDefaults.standard.set(period.rawValue, forKey: Self.periodKey) }
    }
    private var summary = PeriodSummary(total: 0, daysWithCompletions: 0, choresWithCompletions: 0, rows: [])

    private let cellIdentifier = "SummaryChoreCell"

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Summary"
        view.backgroundColor = .systemBackground

        if let saved = UserDefaults.standard.string(forKey: Self.periodKey),
           let stored = SummaryPeriod(rawValue: saved) {
            period = stored
        }
        segment.selectedSegmentIndex = SummaryPeriod.allCases.firstIndex(of: period) ?? 0
        segment.addTarget(self, action: #selector(periodChanged), for: .valueChanged)
        segment.translatesAutoresizingMaskIntoConstraints = false

        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.separatorStyle = .singleLine
        tableView.register(SummaryChoreCell.self, forCellReuseIdentifier: cellIdentifier)
        tableView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(segment)
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            segment.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.sm),
            segment.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            tableView.topAnchor.constraint(equalTo: segment.bottomAnchor, constant: Theme.Spacing.sm),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // Text-size changes rebuild the header (its height is measured, not auto-layout-driven)
        // and reflow the rows.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (vc: SummaryVC, _) in
            vc.reload()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The header is measured against the table's width, which is only final once the view
        // has been on screen; entries logged elsewhere show up here too.
        reload()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // The header's height is measured against the table's width, so a width change
        // (rotation) needs a re-measure instead of a stale frame.
        let width = tableView.bounds.width
        if width > 0, width != lastHeaderWidth {
            rebuildHeader()
        }
    }

    private var lastHeaderWidth: CGFloat = 0

    @objc private func periodChanged() {
        period = SummaryPeriod.allCases[segment.selectedSegmentIndex]
        reload()
    }

    // MARK: - Data

    private func reload() {
        guard store.isAvailable else { return }
        do {
            // Archived types are included on purpose: an archived chore still carries its
            // history into the window, and the summary reports history, not the home list.
            let choreTypes = try store.fetch(ChoreType.fetchRequest())
            let events = try store.fetch(ChoreEvent.fetchRequest())
            summary = SummaryStats.summary(for: period, choreTypes: choreTypes, events: events)
        } catch {
            presentStoreError(error)
            return
        }
        rebuildHeader()
        tableView.reloadData()
    }

    // MARK: - Header (overview + chart)

    /// Rebuilds the table header: the overview card, plus the chart card when the window holds
    /// completions. The header's height is measured like `SelectedChoreVC`'s, because the
    /// container's frame is assigned by the table rather than driven by constraints.
    private func rebuildHeader() {
        let width = tableView.bounds.width > 0 ? tableView.bounds.width : view.bounds.width
        guard width > 0 else { return }
        lastHeaderWidth = width

        let container = UIView()
        // The header container stays frame-driven (autoresizing): the table view assigns its
        // frame on every layout pass, and flexibleWidth lets it follow the table on rotation.
        // Disabling that translation lets Auto Layout re-solve the container from its content's
        // intrinsic sizes instead — the chart's SwiftUI ideal width then collapses the header
        // narrower than the table.
        container.autoresizingMask = [.flexibleWidth]

        var arranged: [UIView] = [overviewCard()]
        if summary.total > 0 {
            arranged.append(chartCard())
        }

        let stack = UIStackView(arrangedSubviews: arranged)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.md
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: Theme.Spacing.sm),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -Theme.Spacing.sm),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Theme.Spacing.md),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Theme.Spacing.md)
        ])

        let fitting = container.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        container.frame = CGRect(x: 0, y: 0, width: width, height: fitting.height)
        tableView.tableHeaderView = container
    }

    private func overviewCard() -> UIView {
        let headline = Typography.label(Typography.title)
        headline.text = summary.total > 0
            ? "\(summary.total) \(summary.total == 1 ? "chore" : "chores") done \(period.phrase)"
            : "Nothing logged \(period.phrase)"

        let detail = Typography.label(Typography.subheadline, color: .secondaryLabel)
        detail.text = summary.total > 0
            ? "across \(summary.daysWithCompletions) \(summary.daysWithCompletions == 1 ? "day" : "days") · \(summary.choresWithCompletions) \(summary.choresWithCompletions == 1 ? "chore" : "chores")"
            : "Log a chore from the home list and it will show up here."
        detail.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [headline, detail])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false

        return card(with: stack)
    }

    /// Horizontal bars — one row per chore with completions in the window: the name and count
    /// on one line, a proportional fill on a track beneath.
    ///
    /// Phase 4 started this chart in Swift Charts, but the iOS 26+ SDK renders a horizontal
    /// `BarMark` chart with each category label above its bar row (a cramped list style at
    /// nine-plus chores) while the vertical-column alternative rotates long chore names. The
    /// UIKit drawing below gives the classic name-left / bar-right layout on every supported
    /// iOS version, and sizes from content instead of needing a fixed chart height.
    private func chartCard() -> UIView {
        let caption = Typography.label(Typography.footnote, color: .secondaryLabel)
        caption.text = "Completions by chore"

        let maxCount = max(1, summary.rows.map(\.count).max() ?? 1)
        var arranged: [UIView] = [caption]
        for row in summary.rows {
            arranged.append(chartBarRow(name: row.choreType.name ?? "Untitled chore",
                                        count: row.count,
                                        maxCount: maxCount))
        }

        let stack = UIStackView(arrangedSubviews: arranged)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.md
        stack.translatesAutoresizingMaskIntoConstraints = false

        return card(with: stack)
    }

    /// One bar row: name left, count right, track with a proportional fill beneath. The fill's
    /// width is a multiplier of the track's, so it reflows with Dynamic Type and rotation.
    private func chartBarRow(name: String, count: Int, maxCount: Int) -> UIView {
        let row = UIView()

        let nameLabel = Typography.label(Typography.subheadline)
        nameLabel.text = name
        nameLabel.numberOfLines = 0
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let countLabel = Typography.label(Typography.subheadline, color: .secondaryLabel)
        countLabel.text = "\(count)"
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let track = UIView()
        track.backgroundColor = .tertiarySystemFill
        track.layer.cornerRadius = Theme.Spacing.xs
        let fill = UIView()
        fill.backgroundColor = Theme.accent
        fill.layer.cornerRadius = Theme.Spacing.xs

        row.addSubview(nameLabel)
        row.addSubview(countLabel)
        row.addSubview(track)
        track.addSubview(fill)

        for view in [nameLabel, countLabel, track, fill] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }

        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: row.topAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: countLabel.leadingAnchor,
                                                constant: -Theme.Spacing.sm),

            countLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor),
            countLabel.trailingAnchor.constraint(equalTo: row.trailingAnchor),

            track.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: Theme.Spacing.xs),
            track.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            track.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            track.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            track.heightAnchor.constraint(equalToConstant: Theme.Spacing.sm),

            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.widthAnchor.constraint(equalTo: track.widthAnchor,
                                        multiplier: CGFloat(count) / CGFloat(maxCount))
        ])
        return row
    }

    private func card(with content: UIView) -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemBackground
        card.layer.cornerRadius = Theme.CornerRadius.card
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.layoutMarginsGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: card.layoutMarginsGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: card.layoutMarginsGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: card.layoutMarginsGuide.trailingAnchor)
        ])
        return card
    }

    // MARK: - Table view data source

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        summary.rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: cellIdentifier,
                                                       for: indexPath) as? SummaryChoreCell else {
            return UITableViewCell()
        }
        cell.configure(with: summary.rows[indexPath.row])
        return cell
    }
}