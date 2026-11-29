import SwiftUI

/// The app's primary action, in the toolbar where the HIG puts actions on the
/// current view. Prominent glass tints it as the one focal point on the bar.
struct AddPaymentToolbarButton: View {
    let action: @MainActor () -> Void

    var body: some View {
        Button("Add payment", systemImage: "plus", action: action)
            .buttonStyle(.glassProminent)
            .accessibilityInputLabels([Text("Add payment"), Text("Add"), Text("Plus"), Text("New payment")])
    }
}
