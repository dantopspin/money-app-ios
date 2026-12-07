import SwiftUI

/// Native menu actions: the system owns presentation, focus and dismissal.
struct AddMenuItems: View {
    @Environment(PurchaseManager.self) private var purchases
    let onPick: @MainActor (CaptureMode) -> Void

    var body: some View {
        ForEach(CaptureMode.allCases) { mode in
            Button {
                onPick(mode)
            } label: {
                Label {
                    Text(mode == .snap && !ProFeature.receipt.allows(isPro: purchases.isPro) ? "Snap it · Pro" : mode.title)
                } icon: {
                    Image(systemName: mode == .snap && !ProFeature.receipt.allows(isPro: purchases.isPro) ? "lock" : mode.systemImage)
                }
            }
        }
    }
}
