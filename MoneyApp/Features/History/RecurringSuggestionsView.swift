import SwiftUI

struct RecurringSuggestionsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var maskBalances = false
    @State private var selection: RecurringSuggestions.Candidate?

    var body: some View {
        let candidates = RecurringSuggestions.candidates(payments: store.payments, bills: store.bills, today: store.startOfToday, calendar: store.calendar)
        List {
            Section {
                if candidates.isEmpty {
                    Text("No recurring patterns found yet.").foregroundStyle(Palette.iron)
                }
                ForEach(candidates) { candidate in
                    Button { selection = candidate } label: {
                        VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                            Text(candidate.name).font(.rowTitle)
                            Text(candidate.repeats.title).font(.rowDetail)
                            Text(maskBalances ? "••••••" : candidate.amount.formatted(locale: locale))
                                .font(.rowValue)
                                .accessibilityLabel(maskBalances ? Text("Hidden") : Text(candidate.amount.formatted(locale: locale)))
                            Text(candidate.nextDue, format: .dateTime.day().month()).font(.rowDetail)
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                    .disabled(store.isWriteBlocked || store.sharing.isActive || maskBalances)
                }
            } footer: {
                Text("Suggestions use repeated recorded expenses. Review the next due date before saving a new bill. Past payments stay unchanged.")
            }
            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .nativeInteractivePop()
        .softTopEdge()
        .navigationTitle("Recurring suggestions")
        .sheet(item: $selection) { candidate in
            AddBillSheet(suggestion: candidate)
        }
    }
}
