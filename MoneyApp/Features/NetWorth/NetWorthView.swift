import SwiftUI

/// "Your total": cards + things you own + money owed to you − money you owe.
/// Always live; no monthly snapshot chore.
struct NetWorthView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @State private var editing: Editor?

    private enum Editor: Identifiable {
        case thing(OwnedThingDraft), card(Card)
        var id: String {
            switch self {
            case .thing(let draft): "thing-\(draft.id)"
            case .card(let card): "card-\(card.id)"
            }
        }
    }

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Your total")
        } else {
            unmaskedContent
        }
    }

    @ViewBuilder
    private var unmaskedContent: some View {
        let worth = store.netWorth

        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Everything you have, minus what you owe")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                    Text(money(worth.total))
                        .font(.screenValue)
                        .tracking(-0.5)
                        .foregroundStyle(worth.total < 0 ? Palette.over : Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .rollingNumber(worth.total)
                    if worth.skippedOtherCurrency > 0 {
                        Label("^[\(worth.skippedOtherCurrency) item](inflect: true) in other currencies not counted yet", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(Palette.iron)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }

            Section("Cards") {
                ForEach(store.cards) { card in
                    Button { editing = .card(card) } label: {
                        LabeledContent(card.name, value: store.balance(of: card).formatted(locale: locale))
                    }
                    .tint(Palette.ink)
                }
            }

            Section {
                if store.things.isEmpty {
                    AppEmptyState(title: "No additional assets yet", description: "Savings pots, deposits, a car. Update the value when it changes.", symbol: "plus.circle")
                }
                if #available(iOS 27.0, *) {
                    ForEach(store.things) { thing in
                        thingRow(thing)
                    }
                    // Drag to put the things you own in your own order; no Edit mode.
                    .reorderable()
                } else {
                    ForEach(store.things) { thing in
                        thingRow(thing)
                    }
                    .onMove { offsets, destination in
                        store.things.move(fromOffsets: offsets, toOffset: destination)
                        store.save()
                    }
                }
                Button("Add something you own", systemImage: "plus") {
                    editing = .thing(OwnedThingDraft(currencyCode: store.currencyCode))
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

            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .modifier(OwnedThingsReorderModifier(store: store))
        .listStyle(.insetGrouped)
        .softTopEdge()
        .navigationTitle("Your total")
        .toolbarTitleDisplayMode(.inlineLarge)
        .sheet(item: $editing) { target in
            switch target {
            case .thing(let draft): OwnedThingEditorSheet(draft: draft)
            case .card(let card): CardEditorSheet(card: card, defaultCurrency: store.currencyCode)
            }
        }
    }

    private func thingRow(_ thing: OwnedThing) -> some View {
        Button {
            editing = .thing(OwnedThingDraft(thing: thing))
        } label: {
            LabeledContent(thing.name, value: thing.value.formatted(locale: locale))
        }
        .tint(Palette.ink)
        .swipeActions {
            Button(role: .destructive) { store.deleteThing(thing) } label: { Label { Text("Delete") } icon: { Image.app("trash") } }
        }
    }

    private func money(_ minor: Int) -> String {
        Money(minorUnits: minor, currencyCode: store.currencyCode).formatted(locale: locale)
    }
}

private struct OwnedThingsReorderModifier: ViewModifier {
    let store: MoneyStore

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.reorderContainer(for: OwnedThing.self) { change in
                change.apply(to: &store.things)
                store.save()
            }
        } else {
            content
        }
    }
}
