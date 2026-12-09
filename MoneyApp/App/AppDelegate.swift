@preconcurrency import CloudKit
import UIKit
@preconcurrency import UserNotifications

/// Only here for what SwiftUI has no modifier for yet: iCloud share invitations
/// arrive through the scene delegate, and notifications need a delegate.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    // MARK: UNUserNotificationCenterDelegate

    /// A bill reminder that arrives while the app is open still shows.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run {
            AppLock.shared.isLocked ? [] : [.banner, .list]
        }
    }

    /// Tapping a reminder opens the screen it's about.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let target = response.notification.request.content.targetContentIdentifier
        await MainActor.run {
            guard !MoneyStore.shared.isWriteBlocked else { return }
            if target == "settings" {
                AppRouter.shared.presentSettingsIfReady()
            } else if let url = URL(string: "moneyapp://today") {
                AppRouter.shared.open(url)
            }
        }
    }

    /// "Money Notification Settings" in the system's Settings opens ours.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        Task { @MainActor in
            guard !MoneyStore.shared.isWriteBlocked else { return }
            AppRouter.shared.presentSettingsIfReady()
        }
    }
}
