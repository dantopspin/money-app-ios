import SwiftUI

struct RecurringSuggestionsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var maskBalances = false
    var forSubscriptions = false
    @State private var selection: RecurringSuggestions.Candidate?

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Recurring suggestions")
        } else {
            suggestions
        }
    }

    private var suggestions: some View {
        let candidates = RecurringSuggestions.candidates(payments: store.payments, bills: store.bills, today: store.startOfToday, calendar: store.calendar)
        return List {
            Section {
                if candidates.isEmpty {
                    Text("No recurring patterns found yet.").foregroundStyle(Palette.iron)
                }
                ForEach(candidates) { candidate in
                    Button { selection = candidate } label: {
                        VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                            Text(candidate.name).font(.rowTitle)
                            Text(AppLanguage.localized(candidate.repeats.title, locale: locale)).font(.rowDetail)
                            Text("Matching payments: \(candidate.evidenceCount)").font(.rowDetail).foregroundStyle(Palette.iron)
                            Text(candidate.amount.formatted(locale: locale))
                                .font(.rowValue)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            if let previous = candidate.previousPrice {
                                Text("Previous charge: \(previous.formatted(locale: locale))")
                                    .font(.rowDetail)
                            } else if candidate.varies {
                                Text("Amounts vary. The latest charge is shown.")
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.iron)
                            }
                            Text(candidate.nextDue, format: .dateTime.day().month().locale(locale)).font(.rowDetail)
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                    .disabled(store.isWriteBlocked || store.sharing.isActive)
                }
            } footer: {
                Text("Suggestions use repeated recorded expenses. Review the next due date before saving a new bill. Past payments stay unchanged.")
            }
            TabBarPushedListClearance()
        }
        .koppiScrollSurface(.collectionList)
        .listStyle(.insetGrouped)
        .nativeInteractivePop()
        .navigationTitle("Recurring suggestions")
        .sheet(item: $selection) { candidate in
            FinanceRevealGate {
                AddBillSheet(subscription: forSubscriptions, suggestion: candidate)
            }
        }
    }
}
