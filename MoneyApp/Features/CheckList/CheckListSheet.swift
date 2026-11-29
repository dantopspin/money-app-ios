import SwiftUI

/// Payments the app caught, waiting for a yes.
struct CheckListSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var fixingItem: CheckItem?
    @State private var confirmedTicks = 0

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.checkItems) { item in
                    CheckItemRow(
                        item: item,
                        confirm: { confirm(item) },
                        fix: { fixingItem = item },
                        reject: { reject(item) }
                    )
                }
            }
            .listStyle(.insetGrouped)
            .softTopEdge()
            .overlay {
                if store.checkItems.isEmpty {
                    ContentUnavailableView {
                        Label {
                            Text("All checked")
                        } icon: {
                            Image(systemName: "checkmark.circle")
                                .transition(.symbolEffect(.drawOn))
                        }
                    } description: {
                        Text("New payments the app catches will wait here.")
                    }
                    .transition(.appRise)
                }
            }
            .navigationTitle("Check list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("All look right", action: confirmAll)
                        .disabled(store.checkItems.isEmpty)
                }
            }
            .sheet(item: $fixingItem, onDismiss: resolveFixed) { item in
                AddPaymentSheet(editing: item.asPayment)
            }
            .haptic(.success, trigger: confirmedTicks)
        }
        .presentationDetents([.medium, .large])
    }

    private func confirm(_ item: CheckItem) {
        withAnimation(.appSmooth) { store.confirm(item) }
        confirmedTicks += 1
    }

    private func reject(_ item: CheckItem) {
        withAnimation(.appSmooth) { store.reject(item) }
    }

    private func confirmAll() {
        withAnimation(.appSmooth) { store.confirmAll() }
        confirmedTicks += 1
    }

    private func resolveFixed() {
        for item in store.checkItems {
            store.resolveIfSaved(item)
        }
    }
}

#Preview {
    CheckListSheet()
        .environment(MoneyStore.sample())
}
