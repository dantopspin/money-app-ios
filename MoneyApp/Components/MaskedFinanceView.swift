import SwiftUI

/// A financial dashboard can reveal values through graphs, ratios and accessibility.
/// Replace its content while masked rather than merely blurring the numbers.
struct MaskedFinanceView: View {
    let title: LocalizedStringKey
    @AppStorage("today.maskBalances") private var masked = false

    var body: some View {
        List {
            Section {
                AppEmptyState(title: "Balances hidden", description: "Reveal amounts to view this financial detail.", symbol: "eye.slash") {
                    EmptyStateAction(title: "Reveal amount") { masked = false }
                }
            }
            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .nativeInteractivePop()
        .softTopEdge()
        .navigationTitle(title)
    }
}
