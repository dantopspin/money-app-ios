import SwiftUI
import UIKit

/// Hands Home Screen quick actions to the router.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    private var privacyCovers: [UIView] = []

    func sceneWillResignActive(_ scene: UIScene) {
        guard (AppLock.shared.isEnabled || AppLock.shared.isBusy), let windowScene = scene as? UIWindowScene else { return }
        clearPrivacyCovers()
        for window in windowScene.windows where !window.isHidden {
            let cover = UIView(frame: window.bounds)
            cover.backgroundColor = UIColor(Palette.ground) // design-lint: ignore (bridge existing Palette token to UIKit)
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            window.addSubview(cover)
            privacyCovers.append(cover)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        AppLock.shared.foreground()
        clearPrivacyCovers()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        AppLock.shared.background()
        if AppLock.shared.isLocked {
            AppRouter.shared.sheet = nil
            AppRouter.shared.todayDestination = nil
            AppRouter.shared.isAddMenuOpen = false
            AppRouter.shared.isTouring = false
        }
    }

    private func clearPrivacyCovers() {
        privacyCovers.forEach { $0.removeFromSuperview() }
        privacyCovers.removeAll()
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem {
            perform(item)
        }
    }

    /// Quick action chosen while the app was in the background.
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(perform(shortcutItem))
    }

    @discardableResult
    private func perform(_ item: UIApplicationShortcutItem) -> Bool {
        guard !MoneyStore.shared.isWriteBlocked else { return false }
        guard let action = QuickAction(rawValue: item.type) else { return false }
        AppRouter.shared.perform(action)
        return true
    }


}
