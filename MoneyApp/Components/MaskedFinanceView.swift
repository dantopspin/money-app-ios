import SwiftUI

/// A financial dashboard can reveal values through graphs, ratios and accessibility.
/// Replace its content while masked rather than merely blurring the numbers.
struct MaskedFinanceView: View {
    let title: LocalizedStringKey
    @AppStorage("today.maskBalances") private var masked = false

    var body: some View {
        List {
            Section {
                ContentUnavailableView {
                    Label { Text("Balances hidden") } icon: { Image.app("eye.slash") }
                } description: {
                    Text("Reveal amounts to view this financial detail.")
                } actions: {
                    Button("Reveal amount") { masked = false }
                        .koppiGlassButton()
                        .frame(minHeight: Metrics.minTapTarget)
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
