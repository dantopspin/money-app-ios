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
                Section {
                    ForEach(store.checkItems) { item in
                        CheckItemRow(
                            item: item,
                            confirm: { confirm(item) },
                            fix: { fixingItem = item },
                            reject: { reject(item) }
                        )
                    }
                } header: {
                    if !store.checkItems.isEmpty {
                        Text("Confirm captured payments to count them in your daily number. Review bank alerts and possible duplicates individually.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                            .textCase(nil)
                            .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                    }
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
                            Image.app("checkmark.circle")
                                .transition(.symbolEffect(.drawOn)) // design-lint: ignore — system symbol transition respects Reduce Motion.
                        }
                    } description: {
                        Text("New payments the app catches will wait here.")
                    }
                    .transition(.appRise)
                }
            }
            .navigationTitle("Check list")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Keep all \(store.checkItems.filter { $0.source != .bankAlert && !$0.isMaybeDuplicate }.count)", role: .confirm, action: confirmAll)
                        .disabled(!store.checkItems.contains { $0.source != .bankAlert && !$0.isMaybeDuplicate })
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
        if item.needsCardSelection == true {
            fixingItem = item
            return
        }
        withAnimation(.appSmooth) { store.confirm(item) }
        if !store.checkItems.contains(where: { $0.id == item.id }) { confirmedTicks += 1 }
    }

    private func reject(_ item: CheckItem) {
        withAnimation(.appSmooth) { store.reject(item) }
    }

    private func confirmAll() {
        let before = store.checkItems.count
        withAnimation(.appSmooth) { store.confirmAll() }
        if store.checkItems.count < before { confirmedTicks += 1 }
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
