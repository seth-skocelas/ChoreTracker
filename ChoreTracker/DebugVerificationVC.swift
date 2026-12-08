//
//  DebugVerificationVC.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/7/25.
//  Copyright © 2025 Seth Skocelas. All rights reserved.
//

#if DEBUG

import UIKit

/// Appearance and Dynamic Type overrides read from launch arguments, so a verification run needs no
/// taps and can screenshot the real screens: `--debug-content-size=ax-xxxl` renders the home list
/// at the largest accessibility size. Debug-only: compiled out of Release.
enum DebugLaunchOptions {

    static let appearanceArgument = "--debug-appearance="
    static let contentSizeArgument = "--debug-content-size="

    static var appearance: UIUserInterfaceStyle? {
        argumentValue(for: appearanceArgument).flatMap {
            switch $0 {
            case "light": .light
            case "dark": .dark
            case "system": .unspecified
            default: nil
            }
        }
    }

    static var contentSize: UIContentSizeCategory? {
        argumentValue(for: contentSizeArgument).flatMap {
            switch $0 {
            case "large": .large
            case "ax-large": .accessibilityExtraLarge
            case "ax-xxxl": .accessibilityExtraExtraExtraLarge
            default: nil
            }
        }
    }

    static func apply(to window: UIWindow) {
        if let appearance {
            window.overrideUserInterfaceStyle = appearance
        }
        if let contentSize {
            window.traitOverrides.preferredContentSizeCategory = contentSize
        }
    }

    private static func argumentValue(for prefix: String) -> String? {
        ProcessInfo.processInfo.arguments.first { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
    }
}

/// Appearance, Dynamic Type and token check screen. Debug-only: it is compiled out of Release, so
/// it can never ship.
///
/// Launch with `--debug-verification` (Xcode scheme arguments, or
/// `XCUIApplication().launch(arguments: ["--debug-verification"])`) and this becomes the root
/// screen. It becomes the root rather than a modal so the appearance override it sets applies to
/// the whole app when you open the real screens from it.
final class DebugVerificationVC: UIViewController {

    static let launchArgument = "--debug-verification"

    private let startingAppearance: UIUserInterfaceStyle
    private let startingContentSize: UIContentSizeCategory?

    private let appearanceControl = UISegmentedControl(items: ["System", "Light", "Dark"])
    private let typeControl = UISegmentedControl(items: ["Default", "AX Large", "AX XXXL"])
    private let previewContainer = UIView()
    private let storeStatusLabel = Typography.label(Typography.footnote, color: .secondaryLabel)

    init(startingAppearance: UIUserInterfaceStyle = .unspecified,
         startingContentSize: UIContentSizeCategory? = nil) {
        self.startingAppearance = startingAppearance
        self.startingContentSize = startingContentSize
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Mirrors the launch arguments in the two controls; the overrides themselves are applied to
    /// the window by the scene delegate.
    static func fromLaunchArguments() -> DebugVerificationVC {
        DebugVerificationVC(startingAppearance: DebugLaunchOptions.appearance ?? .unspecified,
                            startingContentSize: DebugLaunchOptions.contentSize)
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Design check"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done, target: self, action: #selector(openApp)
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Open App"

        appearanceControl.selectedSegmentIndex = switch startingAppearance {
        case .light: 1
        case .dark: 2
        default: 0
        }
        appearanceControl.addTarget(self, action: #selector(appearanceChanged), for: .valueChanged)
        typeControl.selectedSegmentIndex = switch startingContentSize {
        case .accessibilityExtraLarge: 1
        case .accessibilityExtraExtraExtraLarge: 2
        default: 0
        }
        typeControl.addTarget(self, action: #selector(typeChanged), for: .valueChanged)

        storeStatusLabel.numberOfLines = 0
        storeStatusLabel.text = storeStatusText()

        let stack = UIStackView(arrangedSubviews: [
            sectionLabel("Appearance"), appearanceControl,
            sectionLabel("Dynamic Type"), typeControl,
            sectionLabel("Status chip tints"), swatchRow(),
            sectionLabel("Row preview"), previewView(),
            storeStatusLabel
        ])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.md
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.md),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.md),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.md),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
    }

    // MARK: - Toggles

    /// The overrides need a window, which only exists once the scene has made this screen visible.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyAppearance(startingAppearance)
        applyContentSize(startingContentSize)
    }

    @objc private func appearanceChanged(_ sender: UISegmentedControl) {
        let style: UIUserInterfaceStyle = switch sender.selectedSegmentIndex {
        case 1: .light
        case 2: .dark
        default: .unspecified
        }
        applyAppearance(style)
    }

    @objc private func typeChanged(_ sender: UISegmentedControl) {
        let category: UIContentSizeCategory = switch sender.selectedSegmentIndex {
        case 1: .accessibilityExtraLarge
        case 2: .accessibilityExtraExtraExtraLarge
        default: .large
        }
        applyContentSize(category)
    }

    /// Both overrides go on the window, so "Open App" carries them into the real screens: the home
    /// list itself can be read at an accessibility size rather than only the preview row.
    private func applyAppearance(_ style: UIUserInterfaceStyle) {
        view?.window?.overrideUserInterfaceStyle = style
    }

    private func applyContentSize(_ category: UIContentSizeCategory?) {
        guard let window = view?.window else { return }
        window.traitOverrides.preferredContentSizeCategory = category ?? .large
    }

    @objc private func openApp() {
        view?.window?.rootViewController = UIStoryboard(name: "Main", bundle: nil)
            .instantiateInitialViewController()
    }

    // MARK: - Content

    private func sectionLabel(_ text: String) -> UILabel {
        let label = Typography.label(Typography.footnote, color: .secondaryLabel)
        label.text = text.uppercased()
        // Section headers wrap rather than truncate at the accessibility sizes.
        label.numberOfLines = 0
        return label
    }

    private func swatchRow() -> UIView {
        let names: [(String, UIColor)] = [
            ("Accent", Theme.accent),
            ("Overdue", Theme.overdue),
            ("Due today", Theme.dueToday),
            ("Done", Theme.done)
        ]

        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = Theme.Spacing.sm

        for (name, color) in names {
            let swatch = UIView()
            swatch.backgroundColor = color
            swatch.layer.cornerRadius = Theme.CornerRadius.control
            swatch.heightAnchor.constraint(equalToConstant: 40).isActive = true

            let label = Typography.label(Typography.footnote, color: .secondaryLabel)
            label.text = name
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true

            let cell = UIStackView(arrangedSubviews: [swatch, label])
            cell.axis = .vertical
            cell.spacing = Theme.Spacing.xs
            row.addArrangedSubview(cell)
        }
        return row
    }

    /// Mirrors a home row so an accessibility size can be read in place.
    private func previewView() -> UIView {
        let name = Typography.label(Typography.headline, color: .label)
        name.text = "Bathroom"
        let elapsed = Typography.label(Typography.subheadline, color: .secondaryLabel, alignment: .right)
        elapsed.text = "3 days ago"
        elapsed.numberOfLines = 0
        let note = Typography.label(Typography.footnote, color: .secondaryLabel)
        note.text = "Restocked the under-sink cabinet."
        note.numberOfLines = 0

        for label in [name, elapsed, note] {
            label.adjustsFontForContentSizeCategory = true
        }

        let box = UIView()
        box.backgroundColor = .secondarySystemBackground
        box.layer.cornerRadius = Theme.CornerRadius.control

        let row = UIStackView(arrangedSubviews: [name, elapsed])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.sm

        let content = UIStackView(arrangedSubviews: [row, note])
        content.axis = .vertical
        content.spacing = Theme.Spacing.xs
        content.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(content)

        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: box.layoutMarginsGuide.topAnchor),
            content.leadingAnchor.constraint(equalTo: box.layoutMarginsGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: box.layoutMarginsGuide.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: box.layoutMarginsGuide.bottomAnchor)
        ])

        previewContainer.addSubview(box)
        box.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            box.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            box.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),
            box.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor)
        ])
        return previewContainer
    }

    private func storeStatusText() -> String {
        let store = ChoreStore.shared
        guard store.isAvailable else {
            return "Core Data: FAILED — \(store.loadError?.localizedDescription ?? "unknown")"
        }
        let types = (try? store.fetch(ChoreType.fetchRequest()))?.count ?? 0
        let events = (try? store.fetch(ChoreEvent.fetchRequest()))?.count ?? 0
        return "Core Data: loaded · \(types) chore types · \(events) events"
    }
}

#endif
