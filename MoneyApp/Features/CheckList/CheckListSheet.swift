import SwiftUI

/// Payments the app caught, waiting for a yes.
struct CheckListSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var fixingItem: CheckItem?
    @State private var confirmedTicks = 0
    @State private var bulkConfirmationFailed = false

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
                        Text("Confirm captured payments to count them in your daily number. Bank alerts, possible duplicates and payments needing an account review are kept here for individual review.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                            .textCase(nil)
                            .readingLineHeight(Metrics.readingLineHeight)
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
                                .koppiDrawOnTransition() // design-lint: ignore — system symbol transition respects Reduce Motion.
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
                    CloseToolbarButton("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Keep \(store.bulkConfirmableCheckItems.count)", action: confirmAll)
                        .disabled(store.bulkConfirmableCheckItems.isEmpty)
                }
            }
            .sheet(item: $fixingItem, onDismiss: resolveFixed) { item in
                AddPaymentSheet(editing: item.asPayment)
            }
            .alert("Payment not saved", isPresented: $bulkConfirmationFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Try again")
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
        if withAnimation(.appSmooth, { store.confirm(item) }) { confirmedTicks += 1 }
        else { bulkConfirmationFailed = true }
    }

    private func reject(_ item: CheckItem) {
        if !withAnimation(.appSmooth, { store.reject(item) }) { bulkConfirmationFailed = true }
    }

    private func confirmAll() {
        let outcome = withAnimation(.appSmooth) { store.confirmAll() }
        if outcome.failed {
            bulkConfirmationFailed = true
        } else if outcome.updated > 0 {
            confirmedTicks += 1
        }
    }

    private func resolveFixed() {
        for item in store.checkItems {
            if !store.resolveIfSaved(item) { bulkConfirmationFailed = true }
        }
    }
}

#Preview {
    CheckListSheet()
        .environment(MoneyStore.sample())
}
