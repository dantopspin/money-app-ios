import SwiftUI

/// "Your total": cards + things you own + money owed to you − money you owe.
/// Always live; no monthly snapshot chore.
struct NetWorthView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var editingThing: OwnedThingDraft?

    var body: some View {
        let worth = store.netWorth

        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Everything you have, minus what you owe")
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                    Text(money(worth.total))
                        .font(.medeo(44, weight: .semibold, relativeTo: .largeTitle))
                        .foregroundStyle(worth.total < 0 ? Palette.over : Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .contentTransition(.numericText(value: Double(worth.total)))
                        .animation(.appSnappy, value: worth.total)
                    if worth.skippedOtherCurrency > 0 {
                        Label("^[\(worth.skippedOtherCurrency) item](inflect: true) in other currencies not counted yet", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }

            Section("Cards") {
                ForEach(store.cards) { card in
                    LabeledContent(card.name, value: store.balance(of: card).formatted(locale: locale))
                }
            }

            Section {
                ForEach(store.things) { thing in
                    Button {
                        editingThing = OwnedThingDraft(thing: thing)
                    } label: {
                        LabeledContent(thing.name, value: thing.value.formatted(locale: locale))
                    }
                    .tint(Palette.ink)
                    .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { store.deleteThing(thing) }
                        }
                }
                Button("Add something you own", systemImage: "plus") {
                    editingThing = OwnedThingDraft(currencyCode: store.currencyCode)
                }
            } header: {
                Text("Things you own")
            } footer: {
                Text("Savings pots, deposits, a car. Update the value when it changes.")
            }

            Section("Debts") {
                LabeledContent("Owed to you", value: money(worth.owedToYou))
                LabeledContent("You owe", value: money(-worth.youOwe))
                NavigationLink("See all debts", value: PlanDestination.debts)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Your total")
        .sheet(item: $editingThing) { draft in
            OwnedThingEditorSheet(draft: draft)
        }
    }

    private func money(_ minor: Int) -> String {
        Money(minorUnits: minor, currencyCode: store.currencyCode).formatted(locale: locale)
    }
}
