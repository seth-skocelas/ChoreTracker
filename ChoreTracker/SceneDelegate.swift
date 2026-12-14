//
//  SceneDelegate.swift
//  ChoreTracker
//
//  Created by Seth Skocelas on 12/5/25.
//  Copyright © 2025 Seth Skocelas. All rights reserved.
//

import UIKit

/// Owns the window and the UI lifecycle for this scene.
///
/// iOS 26+ refuses to launch apps built against the current SDK that still use the
/// app-delegate life cycle, so the window that used to be created by the storyboard at
/// `application(_:didFinishLaunchingWithOptions:)` is now created here.
class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {

        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.tintColor = Theme.accent
        window.rootViewController = Self.initialRootViewController()
        self.window = window
        window.makeKeyAndVisible()

        #if DEBUG
        // `--debug-appearance=` / `--debug-content-size=` let a verification run reach any
        // appearance or text size without tapping.
        DebugLaunchOptions.apply(to: window)
        QuickAction.auditShortcutTypesInInfoPlist()
        #endif

        // A Home Screen quick action that launched the app now arrives here instead of
        // in `launchOptions[.shortcutItem]`.
        if let shortcutItem = connectionOptions.shortcutItem {
            _ = handle(shortcutItem)
        }
    }

    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {

        // A Home Screen quick action chosen while the app is already running.
        completionHandler(handle(shortcutItem))
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        // Released with no session to restore; Core Data state is already saved.
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // Was `applicationDidBecomeActive`.
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // Was `applicationWillResignActive`.
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // Was `applicationWillEnterForeground`.
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Saving moved here from `applicationWillTerminate`, which scenes never call.
        ChoreStore.shared.saveSilently()
    }

    /// The screen the scene starts on. `--debug-verification` swaps in the Debug-only appearance
    /// and Dynamic Type check; `--debug-migration-check` swaps in the model-migration check.
    /// Both are compiled out of Release builds.
    private static func initialRootViewController() -> UIViewController {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(MigrationCheck.launchArgument) {
            return UINavigationController(rootViewController: MigrationCheckViewController())
        }
        if ProcessInfo.processInfo.arguments.contains(BackupRoundtripCheck.launchArgument) {
            // Touch the store first so its (asynchronous) load starts before the check
            // screen appears and runs against it.
            _ = ChoreStore.shared.isAvailable
            return UINavigationController(rootViewController: BackupRoundtripCheckViewController())
        }
        if ProcessInfo.processInfo.arguments.contains(ReminderDebugScreen.launchArgument) {
            _ = ChoreStore.shared.isAvailable
            return UINavigationController(rootViewController: ReminderDebugScreen())
        }
        if ProcessInfo.processInfo.arguments.contains(DebugVerificationVC.launchArgument) {
            return UINavigationController(rootViewController: DebugVerificationVC.fromLaunchArguments())
        }
        #endif
        return UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController()
            ?? UIViewController()
    }

    /// Opens the Add/Edit Chore sheet from the "Add Completed Chore" quick action.
    /// Returns whether the action was handled.
    private func handle(_ shortcutItem: UIApplicationShortcutItem) -> Bool {

        guard shortcutItem.type == QuickAction.addChoreEventType,
              let navigationController = window?.rootViewController as? UINavigationController else {
            return false
        }

        // Presentation needs the source controller's view in the window hierarchy, which
        // `makeKeyAndVisible()` completes on the next run loop pass.
        DispatchQueue.main.async {
            // The editor is a sheet now rather than the old "aeChore" push segue. Route through
            // the home screen so the empty-store guard applies here too: with no chore types the
            // quick action guides to Manage Chores instead of opening a dead-end form. The home
            // list underneath refreshes when the sheet saves; a sheet does not re-trigger the
            // presenter's appearance callbacks on its own.
            if let home = navigationController.topViewController as? MainVC {
                home.presentAddEventOrGuideToManage()
            } else {
                navigationController.presentChoreEditor()
            }
        }

        return true
    }
}

enum QuickAction {
    /// The type of the Home Screen quick action. `Info.plist` declares the same literal in
    /// `UIApplicationShortcutItems`; the two must agree — if they drift, the quick action
    /// launches the app and nothing happens — so the Debug audit below compares them at
    /// every launch.
    static let addChoreEventType = "com.SJS.ChoreTracker.addChoreEvent"

    #if DEBUG
    /// Fails loudly in Debug when `Info.plist`'s shortcut types drift from this constant: a
    /// declared type with no handler means the quick action would do nothing, and a handler
    /// with no declaration means the quick action would never appear.
    static func auditShortcutTypesInInfoPlist() {
        guard let items = Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems")
            as? [[String: Any]] else {
            assertionFailure("Info.plist declares no UIApplicationShortcutItems")
            return
        }
        let declared = Set(items.compactMap { $0["UIApplicationShortcutItemType"] as? String })
        let known: Set<String> = [addChoreEventType]
        for type in declared.subtracting(known) {
            assertionFailure("Info.plist shortcut type \"\(type)\" has no QuickAction handler — the quick action would do nothing")
        }
        for type in known.subtracting(declared) {
            assertionFailure("QuickAction type \"\(type)\" is not declared in Info.plist — the quick action would never appear")
        }
    }
    #endif
}
