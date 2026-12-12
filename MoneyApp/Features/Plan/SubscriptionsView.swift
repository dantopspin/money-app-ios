import SwiftUI

struct SubscriptionsView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @State private var editor: SubscriptionEditor?

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Subscriptions")
        } else {
            unmaskedContent
        }
    }

    @ViewBuilder
    private var unmaskedContent: some View {
        let model = store.subscriptionsModel
        let summary = model.summary
        let priceChanges = model.priceChanges
        let duplicates = SubscriptionPriceChange.possibleDuplicates(summary.active)
        List {
            Section {
                VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                    Text("Monthly equivalent")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                    Text(summary.monthly?.formatted(locale: locale) ?? "—")
                        .font(.tileValue)
                        .foregroundStyle(Palette.ink)
                    Text("Annual equivalent")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                    Text(summary.annual?.formatted(locale: locale) ?? "—")
                        .font(.rowTitle)
                        .foregroundStyle(Palette.ink)
                    if summary.isEstimate {
                        Text("Converted totals are estimates based on exchange rates.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                    }
                    if summary.monthly == nil || summary.annual == nil {
                        Text("A total is unavailable until all amounts can be valued.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.careText)
                    }
                }
                .accessibilityElement(children: .combine)
            } footer: {
                Text("Estimated recurring costs, not additional spending. Renewals are included in your bills and use your existing bill reminders.")
            }

            Section {
                NavigationLink {
                    RecurringSuggestionsView(forSubscriptions: true)
                } label: {
                    Text("Find subscriptions in my payments")
                }
            }

            Section {
                if summary.active.isEmpty {
                    AppEmptyState(title: "No subscriptions yet", description: "Add a subscription to track upcoming renewals.", symbol: "repeat") {
                        EmptyStateAction(title: "Add subscription") { editor = .new }
                            .disabled(store.isWriteBlocked)
                    }
                }
                ForEach(summary.active) { bill in
                    Button {
                        editor = .edit(bill)
                    } label: {
                        HStack(alignment: .top, spacing: Metrics.rowSpacing) {
                            Image.app(bill.systemImage)
                                .foregroundStyle(Palette.violetText)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                                Text(bill.name).font(.rowTitle).foregroundStyle(Palette.ink)
                                Text((model.nextEditableDueByID[bill.id] ?? store.nextEditableDue(for: bill)).formatted(date: .abbreviated, time: .omitted))
                                    .font(.rowDetail).foregroundStyle(Palette.iron)
                                Text(bill.repeats.title).font(.rowDetail).foregroundStyle(Palette.iron)
                                Text(bill.amount.formatted(locale: locale)).font(.rowTitle).foregroundStyle(Palette.ink)
                                if duplicates.contains(bill.id) {
                                    Text("Possible duplicate subscription")
                                        .font(.rowDetail)
                                        .foregroundStyle(Palette.careText)
                                }
                                if let change = priceChanges[bill.subscriptionIdentity] {
                                    Text(change.increased ? LocalizedStringKey("Renewal price increased") : LocalizedStringKey("Renewal price decreased"))
                                        .font(.rowDetail)
                                        .foregroundStyle(change.increased ? Palette.careText : Palette.ok)
                                    if let difference = change.annualDifference(interval: bill.repeats) {
                                        Text("Estimated annual change: \(difference.formatted(locale: locale))")
                                            .font(.rowDetail)
                                    }
                                    Text("Previous paid bill: \(change.previous.formatted(locale: locale))")
                                        .font(.rowDetail)
                                        .foregroundStyle(Palette.iron)
                                }
                            }
                            Spacer(minLength: 0)
                            Image.app("chevron.right")
                                .foregroundStyle(Palette.ash)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.pressableAction)
                    .disabled(store.isWriteBlocked)
                }
            } header: {
                Text("Upcoming renewals")
                    .font(.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
            }
            TabBarPushedListClearance()
        }
        .koppiScrollSurface(.collectionList)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .nativeInteractivePop()
        .navigationTitle("Subscriptions")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editor = .new } label: { Image.app("plus") }
                    .accessibilityLabel(Text("Add subscription"))
                    .disabled(store.isWriteBlocked)
            }
        }
        .sheet(item: $editor) { value in
            switch value {
            case .new: AddBillSheet(subscription: true)
            case .edit(let bill): AddBillSheet(editing: bill, nextDue: store.nextEditableDue(for: bill))
            }
        }
    }
}

private enum SubscriptionEditor: Identifiable {
    case new, edit(Bill)
    var id: String {
        switch self {
        case .new: "new"
        case .edit(let bill): bill.id.uuidString
        }
    }
}
