import SwiftUI

/// Plan, as on the design board: the day's number, the period's money split into
/// Bills | Put aside | Free to spend, the bills before payday, then More.
/// A scroll view of cards rather than a grouped list, so it looks like the board
/// and the split's drag only redraws what it changes.
struct PlanView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(AppRouter.self) private var router
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.zoomNamespace) private var rootZoom
    @Namespace private var localZoom
    private var paydayZoom: Namespace.ID { rootZoom ?? localZoom }
    /// Pushed destinations (Debts, Net Worth) so re-tapping Plan can pop to root.
    @State private var path: [PlanDestination] = []
    /// The one sheet Plan shows, if any.
    @State private var sheet: PlanSheet?
    /// The split's value while its handle is being dragged, so the number above follows.
    @State private var liveSetAside: Int?
    @State private var scrollPosition = ScrollPosition(edge: .top)

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                AdaptiveTwoColumn(spacing: 18) {
                    paydayPill
                        .frame(maxWidth: .infinity, alignment: .trailing)

                    if maskBalances {
                        Button("Reveal amount") { maskBalances = false }
                            .buttonStyle(.glass)
                            .frame(minHeight: Metrics.minTapTarget)
                    } else {
                    VStack(alignment: .leading, spacing: 12) {
                        PlanSplitBar(
                            limit: store.plan.limit.minorUnits,
                            bills: store.billsTotalThisPeriod,
                            setAside: store.plan.setAside ?? 0,
                            maxSetAside: store.maxSetAside,
                            currencyCode: store.currencyCode,
                            billCount: store.billsThisPeriod.count,
                            live: $liveSetAside
                        ) { store.setAside($0) }
                        PlanSetAsideStepper(
                            setAside: liveSetAside ?? store.plan.setAside ?? 0,
                            maxSetAside: store.maxSetAside,
                            step: PlanSplit.step(limit: store.plan.limit.minorUnits, currencyCode: store.currencyCode),
                            currencyCode: store.currencyCode,
                            isDragging: liveSetAside != nil
                        ) { store.stepSetAside(by: $0) }
                        PlanDailyRate(
                            daily: previewDaily,
                            days: store.daysUntilPayday,
                            currencyCode: store.currencyCode,
                            isDragging: liveSetAside != nil
                        )
                        Text(splitHint)
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                            .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                    }
                    }
                } trailing: {
                    if !maskBalances {
                    billsSection

                    let limits = limitRows
                    if !limits.isEmpty {
                        sectionTitle("Category limits")
                        card {
                            ForEach(limits) { row in
                                CategoryLimitRow(row: row)
                                    .padding(.vertical, Metrics.groupedRowVertical)
                                if row.id != limits.last?.id { divider }
                            }
                        }
                    }

                    }
                    moreSection
                }
                .containerHorizontalMargins()
            }
            .scrollPosition($scrollPosition)
            .tabBarScrollClearance()
            // Swipe actions on the bill rows outside a List (iOS 27).
            .swipeActionsContainer()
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

    private var paydayPill: some View {
        Button { sheet = .payday } label: {
            Label {
                Text("Payday \(store.plan.end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)))")
            } icon: {
                Image.app("calendar").foregroundStyle(Palette.violetText)
            }
            .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Palette.paper, in: .capsule)
            .frame(minHeight: Metrics.minTapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityHint(Text("Edit payday and pay cycle"))
        .matchedTransitionSource(id: ZoomSource.payday, in: paydayZoom)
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
                        .lineHeight(.multiple(factor: Metrics.readingLineHeight))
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

    private var subscriptionCostSummary: String {
        guard !maskBalances else { return "••••••" }
        let summary = SubscriptionSummary(bills: store.bills, today: store.startOfToday, currencyCode: store.currencyCode, rates: store.rates, calendar: store.calendar)
        guard let monthly = summary.monthly, let annual = summary.annual else { return "—" }
        let month = monthly.formatted(locale: locale)
        let year = annual.formatted(locale: locale)
        return summary.isEstimate ? String(localized: "Est. \(month)/month · \(year)/year") : String(localized: "\(month)/month · \(year)/year")
    }

    private var moreSection: some View {
        card {
            NavigationLink(value: PlanDestination.savingsGoals) {
                moreRowLabel(icon: "target", tint: Palette.violetText, fill: Palette.lavender, title: "Savings goals", value: "")
            }
            .buttonStyle(.plain)
            divider
            NavigationLink(value: PlanDestination.subscriptions) {
                moreRowLabel(icon: "repeat", tint: Palette.violetText, fill: Palette.lavender, title: "Subscriptions", value: subscriptionCostSummary)
            }
            .buttonStyle(.plain)
            divider
            NavigationLink(value: PlanDestination.upcomingBills) {
                moreRowLabel(icon: "calendar", tint: Palette.violetText, fill: Palette.lavender, title: "Upcoming bills", value: "")
            }
            .buttonStyle(.plain)
            divider
            NavigationLink(value: PlanDestination.recurringIncome) {
                moreRowLabel(icon: "arrow.down.circle", tint: Palette.ok, fill: Palette.ok.opacity(0.15), title: "Recurring income", value: store.activeRecurringIncomes.isEmpty ? "" : "\(store.activeRecurringIncomes.count)")
            }
            .buttonStyle(.plain)
            divider
            NavigationLink(value: PlanDestination.debts) {
                moreRowLabel(icon: "arrow.left.arrow.right", tint: Palette.careText, fill: Palette.care.opacity(0.18), title: "Debts", value: debtSummary)
            }
            .buttonStyle(.plain)
            divider
            NavigationLink(value: PlanDestination.netWorth) {
                moreRowLabel(icon: "sum", tint: Palette.ok, fill: Palette.ok.opacity(0.15), title: "Your total", value: maskBalances ? "••••••" : Money(minorUnits: store.netWorth.total, currencyCode: store.currencyCode).formatted(locale: locale, showsFraction: false))
            }
            .buttonStyle(.plain)
        }
    }

    private func moreRowLabel(icon: String, tint: Color, fill: Color, title: LocalizedStringResource, value: String) -> some View {
        HStack(spacing: 12) {
            Image.app(icon)
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(fill, in: .rect(cornerRadius: Metrics.chipRadius))
                .accessibilityHidden(true)
            Text(title)
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Text(value)
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
                .lineLimit(1)
            Image.app("chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.ash)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 56)
        .contentShape(.rect)
    }

    private func sectionTitle(_ title: LocalizedStringResource) -> some View {
        Text(title)
            .font(.sectionTitle)
            .accessibilityAddTraits(.isHeader)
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

    // MARK: Numbers

    /// Today's daily amount, moved by however much the handle is being dragged.
    private var previewDaily: Int {
        guard let liveSetAside else { return store.allowance.dailyAmount }
        var preview = store.plan
        preview.setAside = min(max(0, liveSetAside), store.maxSetAside)
        return AllowanceCalculator.compute(plan: preview, payments: store.payments, bills: store.bills, now: store.now, calendar: store.calendar, rates: store.rates).dailyAmount
    }

    private var splitHint: LocalizedStringResource {
        let saved = liveSetAside ?? store.plan.setAside ?? 0
        guard saved > 0 else { return "Drag the handle, or tap − and +. Every day’s number follows." }
        let amount = Money(minorUnits: saved, currencyCode: store.currencyCode).formatted(locale: locale, showsFraction: false)
        return "Payday arrives with \(amount) put aside. Drag left to spend more."
    }

    /// "+£40 · −£25", or "None" when there are no open debts.
    private var debtSummary: String {
        guard !maskBalances else { return "••••••" }
        let owed = store.openDebtsTotal(.owedToMe)
        let owe = store.openDebtsTotal(.iOwe)
        var parts: [String] = []
        if owed.minorUnits > 0 { parts.append(String(localized: "+\(owed.formatted(locale: locale, showsFraction: false))")) }
        if owe.minorUnits > 0 { parts.append(String(localized: "You owe \(owe.formatted(locale: locale, showsFraction: false))")) }
        return parts.isEmpty ? String(localized: "None") : parts.joined(separator: " · ")
    }

    private var limitRows: [CategoryLimit] {
        store.plan.categoryLimits
            .map { CategoryLimit(category: $0.key, limit: $0.value, spent: store.spent(on: $0.key), currencyCode: store.currencyCode) }
            .sorted { $0.fraction > $1.fraction }
    }
}

/// The day's number, big, with how many days it's for. Its own view so a drag
/// on the split redraws only this and the bar.
/// What the split above works out to per day, and the one place the two numbers
/// are told apart.
///
/// This was the same size and weight as Today's figure, in the same corner of the
/// screen, 20p away from it — two headline amounts, both unlabelled, one meaning
/// "today after what you've spent" and the other "every day until payday". Here it
/// reads as the result of the split rather than competing with it, and says so.
private struct PlanDailyRate: View {
    let daily: Int
    let days: Int
    let currencyCode: String
    var isDragging = false
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(Money(minorUnits: daily, currencyCode: currencyCode).formatted(locale: locale))
                .font(.tileValue)
                .monospacedDigit()
                .rollingNumber(daily, animated: !isDragging)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("every day for the next ^[\(days) day](inflect: true)")
                .font(.medeo(15, relativeTo: .subheadline))
                .foregroundStyle(Palette.iron)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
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
