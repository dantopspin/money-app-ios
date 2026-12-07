import SwiftUI

enum HistoryDestination: Hashable {
    case charts
}

/// Every payment, grouped by day with day totals. Native List: inset grouped
/// spacing, swipe actions, context menus and search all come from the system.
struct HistoryView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var searchText = ""
    @State private var tokens: [HistoryToken] = []
    @State private var filter: HistoryFilter = .all
    @State private var editingPayment: Payment?
    @State private var deletedCount = 0
    @State private var isImportPresented = false
    @State private var jumpedDay: Date?
    @State private var dateRange: HistoryDateRange?
    @Namespace private var chartsZoom
    @State private var destination: HistoryDestination?

    var body: some View {
        let sections = store.daySections(matching: searchText, tokens: tokens, filter: filter, range: dateRange)

        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.payments) { payment in
                                HistoryRow(
                                    payment: payment,
                                    edit: { editingPayment = payment },
                                    copy: { store.duplicate(payment) },
                                    delete: { delete(payment) }
                                )
                                .listRowBackground(Palette.paper)
                                .listRowInsets(EdgeInsets(top: Metrics.groupedRowVertical, leading: Metrics.groupedHorizontal, bottom: Metrics.groupedRowVertical, trailing: Metrics.groupedHorizontal))
                            }
                        } header: {
                            DayHeader(day: section.day, total: section.totalOut, today: store.startOfToday, calendar: store.calendar)
                        }
                        .id(section.day)
                    }
                }
                .tabBarScrollClearance()
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Palette.ground)
                // A week of days pinned under the title, with the scroll-edge effect.
                .safeAreaBar(edge: .top) {
                    VStack(spacing: 8) {
                        filterChips
                        if showsWeekStrip {
                            WeekStrip(
                                spentByDay: spentByDay,
                                earliest: store.earliestPaymentDate ?? store.now,
                                today: store.startOfToday,
                                calendar: store.calendar,
                                selection: jumpedDay
                            ) { day in
                                jump(to: day, in: sections, proxy: proxy)
                            }
                        }
                    }
                    .background(Palette.ground)
                }
                .softTopEdge()
                .overlay {
                    if sections.isEmpty {
                        if store.payments.isEmpty && searchText.isEmpty && tokens.isEmpty && filter == .all && dateRange == nil {
                            ContentUnavailableView {
                                Label("No payments yet", systemImage: "list.bullet")
                            } description: {
                                Text("Add your first one.")
                            } actions: {
                                Button("Add payment", action: router.presentAdd)
                                    .buttonStyle(.glass)
                                Button("Import from a bank or another app") { isImportPresented = true }
                            }
                        } else {
                            ContentUnavailableView {
                                Label("No matching payments", systemImage: "magnifyingglass")
                            } description: {
                                Text("Try another search or change your filters.")
                            } actions: {
                                Button("Clear filters") {
                                    searchText = ""
                                    tokens = []
                                    filter = .all
                                    dateRange = nil
                                    jumpedDay = nil
                                }
                                .buttonStyle(.glass)
                            }
                        }
                    }
                }
                .searchable(
                    text: $searchText,
                    tokens: $tokens,
                    suggestedTokens: .constant(store.suggestedHistoryTokens(excluding: tokens)),
                    prompt: Text("Note, shop, card or amount")
                ) { token in
                    Label { Text(store.historyTokenTitle(token)) } icon: { Image.app(store.historyTokenSymbol(token)) }
                }
                .onChange(of: store.customCategories) {
                    tokens.removeAll { token in
                        if case .category(.custom(let id)) = token { return !store.customCategories.contains { $0.id == id } }
                        return false
                    }
                }
                .navigationTitle("History")
                // Title and the dates button share one row, as on the board.
                .toolbarTitleDisplayMode(.inlineLarge)
                // With dates picked, say which and what went out in them.
                .navigationSubtitle(subtitle(for: sections))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        DateRangeButton(range: $dateRange, today: store.startOfToday, cycle: HistoryDateRange.currentCycle(plan: store.plan, today: store.now, calendar: store.calendar))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            destination = .charts
                        } label: {
                            Label { Text("Charts") } icon: { Image.app("chart.bar") }
                        }
                        .accessibilityLabel(Text("Charts"))
                    }
                    .matchedTransitionSource(id: "history.charts", in: chartsZoom)
                }
                .navigationDestination(item: $destination) { destination in
                    switch destination {
                    case .charts:
                        ChartsView(initialCustomRange: dateRange)
                            .navigationTransition(.zoom(sourceID: "history.charts", in: chartsZoom))
                    }
                }
                .sheet(isPresented: $isImportPresented) {
                    ImportSheet()
                }
                .sheet(item: $editingPayment) { payment in
                    AddPaymentSheet(editing: payment)
                }
                .haptic(.impact(weight: .medium), trigger: deletedCount)
                .haptic(.selection, trigger: jumpedDay)
                .onChange(of: router.tabRetapEvent) { _, event in
                    guard event?.tab == .history else { return }
                    if destination != nil {
                        destination = nil
                    } else if let top = sections.first?.day {
                        withAnimation(reduceMotion ? nil : .appSmooth) {
                            proxy.scrollTo(top, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    /// Everything · Money out · Money in · Moves, always in view under the search field.
    private var filterChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(HistoryFilter.allCases) { option in
                    Button {
                        filter = option
                    } label: {
                        PillLabel(option.title, vertical: 8.25)
                            .foregroundStyle(filter == option ? Palette.inkInverse : Palette.ink)
                            .background(filter == option ? Palette.ink : Palette.paper, in: .capsule)
                            .frame(minHeight: Metrics.minTapTarget)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(filter == option ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollEdgeFade()
        .containerScrollMargins()
        // A horizontal scroll view takes all the height it's offered; the chips need one row.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func subtitle(for sections: [DaySection]) -> String {
        guard let dateRange else { return "" }
        let rangeText = dateRange.formatted(calendar: store.calendar, now: store.now, locale: locale)
        guard filter == .all || filter == .moneyOut else { return rangeText }
        let out = sections.reduce(0) { $0.addingClamped($1.totalOut.minorUnits) }
        let total = Money(minorUnits: out, currencyCode: store.currencyCode).formatted(locale: locale)
        return String(localized: "\(rangeText) · \(total) out")
    }

    private var showsWeekStrip: Bool {
        searchText.isEmpty && tokens.isEmpty && filter == .all && dateRange == nil && !store.payments.isEmpty
    }

    private var spentByDay: [Date: Money] {
        store.historySpendingByDay
    }

    /// Scrolls to that day, or to the nearest earlier day with payments.
    private func jump(to day: Date, in sections: [DaySection], proxy: ScrollViewProxy) {
        jumpedDay = day
        guard let target = sections.first(where: { $0.day <= day }) ?? sections.last else { return }
        withAnimation(.appSmooth) {
            proxy.scrollTo(target.day, anchor: .top)
        }
    }

    private func delete(_ payment: Payment) {
        guard payment.addedBy == nil else { return }
        withAnimation(.appSmooth) {
            store.delete(payment)
        }
        deletedCount += 1
    }
}

#Preview {
    HistoryView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
}
