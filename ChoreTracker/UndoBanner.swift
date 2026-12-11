//
//  UndoBanner.swift
//  ChoreTracker
//
//  Created by Hermes Agent on 12/10/26.
//  Copyright © 2026 Seth Skocelas. All rights reserved.
//

import UIKit

/// A transient "Undo" banner offered after a destructive action such as deleting a logged entry.
///
/// It slides up over the bottom of the presenting screen, auto-dismisses after a few seconds, and
/// runs its undo handler when tapped. Shown through `UIViewController.showUndoBanner(message:onUndo:)`,
/// which replaces any banner already on screen so only one is ever visible.
final class UndoBanner: UIView {

    /// Runs when the Undo button is tapped; the banner dismisses itself first.
    var onUndo: (() -> Void)?

    private let messageLabel = UILabel()
    private let undoButton = UIButton(type: .system)
    private var hideWork: DispatchWorkItem?

    /// How long the banner stays up before auto-dismissing.
    static let autoHideDelay: TimeInterval = 6

    init(message: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = Theme.CornerRadius.card
        layer.borderWidth = 1

        messageLabel.font = Typography.subheadline
        messageLabel.textColor = .label
        messageLabel.numberOfLines = 2
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.text = message

        undoButton.setTitle("Undo", for: .normal)
        undoButton.titleLabel?.font = Typography.subheadline
        undoButton.titleLabel?.adjustsFontForContentSizeCategory = true
        undoButton.tintColor = Theme.accent
        undoButton.accessibilityLabel = "Undo"
        undoButton.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [messageLabel, undoButton])
        stack.axis = .horizontal
        stack.spacing = Theme.Spacing.md
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.sm),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.sm),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.md),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.sm),
            // Keep the message from squeezing the button to nothing at wide text sizes.
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: undoButton.leadingAnchor,
                                                   constant: -Theme.Spacing.sm),
        ])

        applyBorder()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (banner: UndoBanner, _) in
            banner.applyBorder()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The separator is a static `CGColor`, so it is re-resolved against the current appearance.
    private func applyBorder() {
        layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    /// Adds the banner to `view` pinned above the bottom safe area and animates it in, then
    /// schedules the auto-hide.
    func present(in view: UIView) {
        view.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor,
                                     constant: Theme.Spacing.md),
            trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor,
                                      constant: -Theme.Spacing.md),
            bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                                    constant: -Theme.Spacing.md),
        ])

        // Rise from just below the resting place and fade in; a fixed offset keeps the animation
        // independent of the banner's final laid-out height.
        transform = CGAffineTransform(translationX: 0, y: 24)
        alpha = 0
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut) {
            self.transform = .identity
            self.alpha = 1
        }
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoHideDelay, execute: work)
    }

    @objc private func undoTapped() {
        let handler = onUndo
        dismiss()
        handler?()
    }

    /// Slides the banner out and removes it. Safe to call more than once.
    func dismiss() {
        hideWork?.cancel()
        hideWork = nil
        guard superview != nil else { return }
        UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseIn, animations: {
            self.transform = CGAffineTransform(translationX: 0, y: 24)
            self.alpha = 0
        }, completion: { _ in
            self.removeFromSuperview()
        })
    }

}

extension UIViewController {

    /// Shows a transient undo banner over the bottom of this screen. Any banner already showing is
    /// removed first, so only one is ever visible.
    ///
    /// - Parameters:
    ///   - message: what happened, e.g. "Entry deleted".
    ///   - onUndo: restores the undone state; runs after the banner starts dismissing.
    func showUndoBanner(message: String, onUndo: @escaping () -> Void) {
        for subview in view.subviews where subview is UndoBanner {
            subview.removeFromSuperview()
        }

        let banner = UndoBanner(message: message)
        // The banner dismisses itself before running this handler (see `undoTapped`).
        banner.onUndo = onUndo
        banner.present(in: view)
    }

}
