import SwiftUI

/// Do not mount an amount-bearing editor until the user explicitly reveals balances.
struct FinanceRevealGate<Content: View>: View {
    @AppStorage("today.maskBalances") private var masked = false
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder let content: () -> Content

    var body: some View {
        if masked {
            NavigationStack {
                ContentUnavailableView {
                    Label { Text("Balances hidden") } icon: { Image.app("eye.slash") }
                } description: {
                    Text("Reveal amounts to view this financial detail.")
                } actions: {
                    Button("Reveal amount") { masked = false }
                        .buttonStyle(.glass)
                        .frame(minHeight: Metrics.minTapTarget)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
        } else {
            content()
        }
    }
}
