import SwiftUI

/// Unresolved requests are retained until they can be safely recorded or explicitly discarded.
struct PendingWidgetRequestsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var masked = false
    @State private var requests: [PendingWidgetQuickAdd] = []
    @State private var selected: PendingWidgetQuickAdd?
    @State private var failed = false

    var body: some View {
        List {
            Section {
                if requests.isEmpty {
                    Text("No pending widget requests.").foregroundStyle(Palette.iron)
                }
                ForEach(requests) { request in
                    VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                        Text(request.title).font(.rowTitle)
                        Text(request.requestedAt.formatted(date: .abbreviated, time: .shortened)).font(.rowDetail)
                        Text(masked ? "••••••" : Money(minorUnits: request.amountMinorUnits, currencyCode: request.currencyCode).formatted(locale: locale))
                            .font(.rowValue)
                            .accessibilityLabel(masked ? Text("Hidden") : Text(Money(minorUnits: request.amountMinorUnits, currencyCode: request.currencyCode).formatted(locale: locale)))
                        Button("Discard request", role: .destructive) { selected = request }
                            .frame(minHeight: Metrics.minTapTarget)
                            .disabled(store.isWriteBlocked || store.sharing.isActive)
                    }
                }
            } footer: {
                Text("Requests that cannot be safely recorded stay here. Discarding a request does not delete any recorded payment.")
            }
            Section {
                Button("Retry pending requests") {
                    guard !store.isWriteBlocked, !store.sharing.isActive, !AppLock.shared.isLocked else { return }
                    _ = store.drainPendingWidgetQuickAdds()
                    reload()
                }
                .frame(minHeight: Metrics.minTapTarget)
                .disabled(requests.isEmpty || store.isWriteBlocked || store.sharing.isActive || masked)
            }
            TabBarPushedListClearance()
        }
        .listStyle(.insetGrouped)
        .softTopEdge()
        .navigationTitle("Pending widget requests")
        .onAppear(perform: reload)
        .refreshable { reload() }
        .confirmationDialog("Discard request?", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible) {
            if let request = selected {
                Button("Discard request", role: .destructive) {
                    guard !store.isWriteBlocked, !store.sharing.isActive, !AppLock.shared.isLocked else { return }
                    do {
                        try PendingWidgetQuickAdd.remove(id: request.id)
                        reload()
                    } catch { failed = true }
                    selected = nil
                }
            }
            Button("Cancel", role: .cancel) { selected = nil }
        }
        .alert("Couldn't save", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func reload() {
        requests = PendingWidgetQuickAdd.loadQueue()
    }
}
