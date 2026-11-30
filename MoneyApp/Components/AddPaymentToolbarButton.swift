import SwiftUI

/// The app's primary action, in the toolbar where the HIG puts actions on the
/// current view. Prominent glass tints it as the one focal point on the bar.
/// The Add sheet grows out of it (system zoom), the morph from the MMenu sample.
struct AddPaymentToolbarButton: View {
    /// Which screen's button this is, so the sheet grows out of the right one.
    let sourceID: String
    @Environment(AppRouter.self) private var router
    @Environment(\.sheetZoomNamespace) private var namespace

    var body: some View {
        Button("Add payment", systemImage: "plus") { router.presentAdd(from: sourceID) }
            .sheetZoomSource(sourceID, in: namespace)
            .buttonStyle(.glassProminent)
            .accessibilityInputLabels([Text("Add payment"), Text("Add"), Text("Plus"), Text("New payment")])
    }
}
