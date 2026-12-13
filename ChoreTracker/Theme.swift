//
//  Theme.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/7/25.
//  Copyright © 2025 Seth Skocelas. All rights reserved.
//

import UIKit

/// App-wide design tokens.
///
/// Colours live in `Assets.xcassets` as colour sets with an explicit light and dark value, so a
/// screen never pins a hex that goes unreadable in the other appearance. Spacing and corner radii
/// are named so screens stop inventing their own numbers.
enum Theme {

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
    }

    enum CornerRadius {
        static let control: CGFloat = 8
        static let card: CGFloat = 12
    }

    /// The app tint, applied to the window so nav bar buttons, segments and links follow it.
    static let accent = color("Accent", fallback: .systemBlue)

    /// Status chip tints for the home list: overdue, due today, logged recently.
    static let overdue = color("Overdue", fallback: .systemRed)
    static let dueToday = color("DueToday", fallback: .systemOrange)
    static let done = color("Done", fallback: .systemGreen)

    /// Solid green for surfaces that carry a white foreground — the swipe-to-done action's
    /// background. `done` is a chip *text* color on a light wash; as a solid under white it
    /// would fail contrast, so the solid surface gets its own darker pair of values.
    static let doneSolid = color("DoneSolid", fallback: .systemGreen)

    private static func color(_ name: String, fallback: UIColor) -> UIColor {
        UIColor(named: name) ?? fallback
    }
}

/// Typography tokens. Every font is a Dynamic Type text style; a label using one must also set
/// `adjustsFontForContentSizeCategory = true` so it tracks the user's setting.
enum Typography {

    static let title = UIFont.preferredFont(forTextStyle: .title2)
    static let headline = UIFont.preferredFont(forTextStyle: .headline)
    static let subheadline = UIFont.preferredFont(forTextStyle: .subheadline)
    static let body = UIFont.preferredFont(forTextStyle: .body)
    static let callout = UIFont.preferredFont(forTextStyle: .callout)
    static let footnote = UIFont.preferredFont(forTextStyle: .footnote)

    /// The one place a custom face survives: the nav bar title. A plain 23 pt face — the nav bar
    /// pins its metrics to the default content size (see MainVC), so the title keeps this size at
    /// every Dynamic Type setting instead of scaling into truncation beside the action buttons.
    static var navTitle: UIFont? {
        UIFont(name: "LeagueGothic-Regular", size: 23)
    }

    /// A label wired for Dynamic Type and semantic colour in one call.
    static func label(_ font: UIFont, color: UIColor = .label, alignment: NSTextAlignment = .natural) -> UILabel {
        let label = UILabel()
        label.font = font
        label.textColor = color
        label.textAlignment = alignment
        label.numberOfLines = 1
        label.adjustsFontForContentSizeCategory = true
        return label
    }
}
