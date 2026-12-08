//
//  AppDelegate.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 11/20/16.
//  Copyright © 2016 Seth Skocelas. All rights reserved.
//

import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {

    // The window is owned by SceneDelegate under the scene-based life cycle, and the Core Data
    // stack is owned by ChoreStore rather than the app delegate.

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        applyNavigationBarStyle()
        return true
    }

    /// The bar was pinned to `barStyle="black"` in the storyboard, which painted a black bar with
    /// white title text in light mode and left the title invisible in dark mode. The system bar
    /// appearance resolves per appearance, and the title keeps League Gothic at a Dynamic
    /// Type-scaled size.
    private func applyNavigationBarStyle() {
        var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor.label]
        if let navTitle = Typography.navTitle {
            attributes[.font] = navTitle
        }

        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.titleTextAttributes = attributes

        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }

}
