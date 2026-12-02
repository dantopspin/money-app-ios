@preconcurrency import CloudKit
import UIKit

/// Hands iCloud share invitations to the store and Home Screen quick actions to the router.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Invitation tapped while the app was closed.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            accept(metadata)
        }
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

    /// Invitation tapped while the app was running.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        accept(cloudKitShareMetadata)
    }

    private func accept(_ metadata: CKShare.Metadata) {
        Task { @MainActor in
            guard !MoneyStore.shared.isWriteBlocked else { return }
            await MoneyStore.shared.acceptShare(metadata)
        }
    }
}
