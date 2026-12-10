import SwiftUI

/// A compact financial planning hub.
struct PlanView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(AppRouter.self) private var router
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.zoomNamespace) private var rootZoom
    @Namespace private var localZoom
    private var paydayZoom: Namespace.ID { rootZoom ?? localZoom }
    /// Pushed destinations (Debts, Net Worth) so re-tapping Plan can pop to root.
    @State private var path: [PlanDestination] = []
    /// The one sheet Plan shows, if any.
    @State private var sheet: PlanSheet?
    @State private var scrollPosition = ScrollPosition(edge: .top)

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                    paydayHeader
                    netWorthCard
                    hubGrid
                    if maskBalances {
                        Button("Reveal amount") { maskBalances = false }
                            .koppiGlassButton()
                            .frame(minHeight: Metrics.minTapTarget)
                    } else {
                        billsSection
                            .padding(.top, Metrics.rowSpacing)
                    }
                }
                .padding(.bottom, Metrics.sectionSpacing)
                .containerHorizontalMargins()
            }
            .scrollPosition($scrollPosition)
            .tabBarScrollClearance()
            // Swipe actions on the bill rows outside a List (iOS 27+).
            .koppiSwipeActionsContainer()
            .background(Palette.ground)
            .nativeInteractivePop()
            .scrollIndicators(.hidden)
            .navigationTitle("Plan")
            .toolbarTitleDisplayMode(.inlineLarge)
            .softTopEdge()
            .navigationDestination(for: PlanDestination.self) { destination in
                switch destination {
                case .savingsGoals: SavingsGoalsView()
                case .subscriptions: SubscriptionsView()
                case .upcomingBills: UpcomingBillsCalendarView()
                case .recurringIncome: RecurringIncomesView()
                case .debts: DebtsView()
                case .netWorth: NetWorthView()
                case .categoryLimits: PlanCategoryLimitsView()
                }
            }
            .sheet(item: $sheet) { sheet in
                FinanceRevealGate {
                    switch sheet {
                    case .addBill: AddBillSheet()
                    case .editBill(let bill):
                        AddBillSheet(editing: bill, nextDue: store.nextEditableDue(for: bill))
                    case .payday:
                        EditPlanSheet(plan: store.plan)
                            .navigationTransition(.zoom(sourceID: ZoomSource.payday, in: paydayZoom))
                    }
                }
            }
            .onChange(of: router.tabRetapEvent) { _, event in
                guard event?.tab == .plan else { return }
                if !path.isEmpty {
                    path.removeAll()
                } else {
                    withAnimation(reduceMotion ? nil : .appSmooth) {
                        scrollPosition.scrollTo(edge: .top)
                    }
                }
            }
        }
    }

    // MARK: Pieces

    private var paydayHeader: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text("Next payday · \(store.plan.end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)))")
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button { sheet = .payday } label: {
                Label { Text("Edit plan") } icon: { Image.app("slider.horizontal.3") }
                    .font(.rowDetail)
                    .foregroundStyle(Palette.violetText)
                    .frame(minHeight: Metrics.minTapTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .matchedTransitionSource(id: ZoomSource.payday, in: paydayZoom)
        }
    }

    private var netWorthCard: some View {
        let summary = store.planHubSummary
        return NavigationLink(value: PlanDestination.netWorth) {
            VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                HStack {
                    Text("Your total").font(.rowTitle).foregroundStyle(Palette.iron)
                    Spacer()
                    Image.app("chevron.right").font(.footnote).foregroundStyle(Palette.iron)
                        .accessibilityHidden(true)
                }
                Text(netWorthValue(summary))
                    .font(.screenValue)
                    .foregroundStyle(Palette.ink)
                    .minimumScaleFactor(0.65)
                    .accessibilityLabel(maskBalances ? Text("Hidden") : Text(netWorthValue(summary)))
                Text(netWorthDetail(summary))
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
            .padding(Metrics.groupedHorizontal)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("plan.hub.netWorth")
    }

    private func netWorthValue(_ summary: PlanHubSummary) -> String {
        if maskBalances { return "••••••" }
        if summary.worth.skippedOtherCurrency > 0 { return String(localized: "Unavailable") }
        return Money(minorUnits: summary.worth.total, currencyCode: store.currencyCode).formatted(locale: locale)
    }

    private func netWorthDetail(_ summary: PlanHubSummary) -> String {
        if maskBalances { return String(localized: "Balances hidden") }
        if summary.worth.skippedOtherCurrency > 0 { return String(localized: "Exchange rates unavailable. Foreign-currency totals may be incomplete.") }
        if summary.usesForeignCurrency { return String(localized: "Estimated assets minus liabilities") }
        return String(localized: "Assets minus liabilities")
    }

    private var hubGrid: some View {
        let summary = store.planHubSummary
        let columns = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Grid(alignment: .leading, horizontalSpacing: Metrics.rowSpacing, verticalSpacing: Metrics.rowSpacing) {
            if columns == 1 {
                ForEach(0..<6, id: \.self) { index in
                    GridRow { hubTile(index, summary: summary) }
                }
            } else {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        hubTile(row * 2, summary: summary)
                        hubTile(row * 2 + 1, summary: summary)
                    }
                }
            }
        }
    }

    private func hubTile(_ index: Int, summary: PlanHubSummary) -> some View {
        let tile: (PlanDestination, LocalizedStringResource, String, String)
        switch index {
        case 0:
            tile = (.savingsGoals, "Savings goals", "target", String(localized: "Active goals: \(summary.activeGoals)"))
        case 1:
            let value: String
            if maskBalances { value = String(localized: "Hidden") }
            else if let monthly = summary.subscriptions.monthly, !summary.subscriptions.active.isEmpty {
                let amount = monthly.formatted(locale: locale)
                value = summary.subscriptions.isEstimate ? String(localized: "Est. \(amount)/month") : String(localized: "\(amount)/month")
            } else { value = String(localized: "Subscriptions: \(summary.subscriptions.active.count)") }
            tile = (.subscriptions, "Subscriptions", "repeat", value)
        case 2:
            tile = (.upcomingBills, "Upcoming bills", "calendar", String(localized: "Unpaid this cycle: \(summary.unpaidBills)"))
        case 3:
            tile = (.recurringIncome, "Recurring income", "arrow.down.circle", String(localized: "Income schedules: \(summary.recurringCount)"))
        case 4:
            tile = (.debts, "Debts", "arrow.left.arrow.right", String(localized: "Open debts: \(summary.openDebts)"))
        default:
            tile = (.categoryLimits, "Category limits", "chart.pie", String(localized: "Configured limits: \(summary.limitCount)"))
        }
        return NavigationLink(value: tile.0) {
            VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                HStack {
                    Image.app(tile.2)
                        .foregroundStyle(Palette.violetText)
                        .frame(width: 32, height: 32)
                        .background(Palette.lavender, in: .rect(cornerRadius: Metrics.chipRadius))
                    Spacer(minLength: 0)
                    Image.app("chevron.right").font(.footnote).foregroundStyle(Palette.iron)
                }
                .accessibilityHidden(true)
                Text(tile.1).font(.rowTitle).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(tile.3).font(.rowDetail).foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Metrics.groupedHorizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("plan.hub.tile.\(index)")
    }

    private var billsSection: some View {
        let bills = store.billsThisPeriod
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Bills before payday")
                    .font(.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { sheet = .addBill } label: {
                    Label { Text("Bill") } icon: { Image.app("plus") }
                        .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Palette.violetText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(Palette.lavender, in: .capsule)
                        .frame(minHeight: Metrics.minTapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Add a bill"))
            }

            card {
                if bills.isEmpty {
                    Text("No bills before payday. Add rent, phone and the rest so they're counted before they happen.")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                        .readingLineHeight(Metrics.readingLineHeight)
                        .padding(.vertical, Metrics.groupedRowVertical)
                } else {
                    ForEach(bills) { bill in
                        PlanBillRow(bill: bill) { sheet = .editBill($0) }
                        if bill.id != bills.last?.id { divider.padding(.leading, 8 + Metrics.rowSpacing) }
                    }
                }
            }
        }
    }

    /// White card, the board's 22 pt corners.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, Metrics.groupedHorizontal)
            .padding(.vertical, Metrics.rowTextSpacing)
            .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    private var divider: some View {
        Rectangle()
            .fill(Palette.ink.opacity(0.08))
            .frame(height: 0.5)
    }

}

#Preview {
    PlanView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
}

private enum PlanSheet: Identifiable {
    case addBill
    case editBill(Bill)
    case payday

    var id: String {
        switch self {
        case .addBill: "addBill"
        case .editBill(let bill): "bill.\(bill.id)"
        case .payday: "payday"
        }
    }
}
