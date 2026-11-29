@preconcurrency import CloudKit
import UIKit

/// Hands iCloud share invitations to the store.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Invitation tapped while the app was closed.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            accept(metadata)
        }
    }

    /// Invitation tapped while the app was running.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        accept(cloudKitShareMetadata)
    }

    private func accept(_ metadata: CKShare.Metadata) {
        Task { @MainActor in
            await MoneyStore.shared.acceptShare(metadata)
        }
    }
}
