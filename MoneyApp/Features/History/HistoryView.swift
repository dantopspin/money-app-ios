import SwiftUI

enum HistoryDestination: Hashable {
    case charts, spendingCalendar, recaps, recurringSuggestions, tripBudgets
}

/// Every payment, grouped by day with day totals. Native List: inset grouped
/// spacing, swipe actions, context menus and search all come from the system.
struct HistoryView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.locale) private var locale
    @Environment(\.tabBarClearance) private var tabBarClearance
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum HistorySheet: Identifiable {
        case importFile
        case edit(Payment)

        var id: String {
            switch self {
            case .importFile: "import"
            case .edit(let payment): "edit.\(payment.id)"
            }
        }
    }

    private enum SelectionMode: Equatable {
        case browsing
        case selecting(Set<Payment.ID>)

        var isSelecting: Bool {
            if case .selecting = self { return true }
            return false
        }

        var selectedIDs: Set<Payment.ID> {
            if case .selecting(let ids) = self { return ids }
            return []
        }
    }

    @State private var searchText = ""
    @State private var tokens: [HistoryToken] = []
    @State private var filter: HistoryFilter = .all
    @State private var sheet: HistorySheet?
    @State private var deletedCount = 0
    @State private var jumpedDay: Date?
    @State private var dateRange: HistoryDateRange?
    @Namespace private var chartsZoom
    @State private var selectionMode: SelectionMode = .browsing
    @State private var isBulkDeleteConfirmShown = false
    @State private var bulkFeedbackMessage: String?
    @State private var dismissedSearchConditionIDs: Set<String> = []

    private var isSelecting: Bool { selectionMode.isSelecting }
    private var selectedIDs: Set<Payment.ID> { selectionMode.selectedIDs }

    var body: some View {
        let parsedSearch = store.parsedNaturalSearch(searchText, locale: locale)
        let activeSearchConditions = parsedSearch.conditions.filter { !dismissedSearchConditionIDs.contains($0.id) }
        let naturalFilter = parsedSearch.filter(excluding: dismissedSearchConditionIDs)
        let effectiveQuery = activeSearchConditions.isEmpty ? searchText : parsedSearch.remainingText
        let sections = store.daySections(
            matching: effectiveQuery,
            tokens: tokens,
            filter: filter,
            range: dateRange,
            naturalFilter: naturalFilter,
            locale: locale
        )

        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.payments) { payment in
                                if isSelecting {
                                    Button {
                                        toggleSelection(payment.id)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image.app(selectedIDs.contains(payment.id) ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(selectedIDs.contains(payment.id) ? Palette.violetText : Palette.ash)
                                            HistoryRow(
                                                payment: payment,
                                                edit: {},
                                                copy: {},
                                                delete: {}
                                            )
                                            .allowsHitTesting(false)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .listRowBackground(selectedIDs.contains(payment.id) ? Palette.lavender.opacity(0.35) : Palette.paper)
                                    .listRowInsets(EdgeInsets(top: Metrics.groupedRowVertical, leading: Metrics.groupedHorizontal, bottom: Metrics.groupedRowVertical, trailing: Metrics.groupedHorizontal))
                                } else {
                                    HistoryRow(
                                        payment: payment,
                                        edit: { if !maskBalances { sheet = .edit(payment) } },
                                        copy: { if !maskBalances { store.duplicate(payment) } },
                                        delete: { delete(payment) }
                                    )
                                    .listRowBackground(Palette.paper)
                                    .listRowInsets(EdgeInsets(top: Metrics.groupedRowVertical, leading: Metrics.groupedHorizontal, bottom: Metrics.groupedRowVertical, trailing: Metrics.groupedHorizontal))
                                }
                            }
                        } header: {
                            DayHeader(day: section.day, total: section.totalOut, today: store.startOfToday, calendar: store.calendar)
                        }
                        .id(section.day)
                    }
                    if !isSelecting {
                        TabBarPushedListClearance()
                    }
                }
                .koppiScrollSurface(.collectionList, reservesTabBarClearance: !isSelecting)
                .readableContentWidth(820)
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Palette.ground)
                // A week of days pinned under the title, with the scroll-edge effect.
                .koppiSafeAreaBar(edge: .top) {
                    VStack(spacing: 8) {
                        HStack(spacing: 0) {
                            filterChips
                            if !store.payments.isEmpty {
                                selectionButton
                                    .padding(.trailing, Metrics.groupedHorizontal)
                            }
                        }
                        if !activeSearchConditions.isEmpty {
                            interpretedSearchChips(activeSearchConditions)
                        }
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
                            AppEmptyState(title: "No payments yet", description: "Add your first one.", symbol: "list.bullet") {
                                EmptyStateAction(title: "Add payment", action: router.presentAdd)
                                Button("Import from a bank or another app") { sheet = .importFile }
                                    .frame(minHeight: Metrics.minTapTarget)
                            }
                        } else {
                            AppEmptyState(title: "No matching payments", description: "Try another search or change your filters.", symbol: "magnifyingglass") {
                                if !maskBalances, tokens.isEmpty, filter == .all, dateRange == nil,
                                   activeSearchConditions.isEmpty, let name = store.suggestedSpelling(for: searchText, locale: locale) {
                                    Button("Search for “\(name)”") { searchText = name }
                                        .frame(minHeight: Metrics.minTapTarget)
                                }
                                EmptyStateAction(title: "Clear filters") {
                                    searchText = ""
                                    tokens = []
                                    filter = .all
                                    dateRange = nil
                                    jumpedDay = nil
                                }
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
                .onChange(of: searchText) {
                    dismissedSearchConditionIDs.removeAll()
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
                .koppiNavigationSubtitle(subtitle(for: sections))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        DateRangeButton(range: $dateRange, today: store.startOfToday, cycle: HistoryDateRange.currentCycle(plan: store.plan, today: store.now, calendar: store.calendar))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            router.historyDestination = .charts
                        } label: {
                            Label { Text("Charts") } icon: { Image.app("chart.bar") }
                        }
                        .accessibilityLabel(Text("Charts"))
                        .accessibilityIdentifier("history.charts.button")
                    }
                    .koppiMatchedTransitionSource(id: "history.charts", in: chartsZoom)
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button { router.historyDestination = .spendingCalendar } label: {
                                Label { Text("Spending calendar") } icon: { Image.app("calendar") }
                            }
                            Button { router.historyDestination = .recurringSuggestions } label: {
                                Label { Text("Recurring suggestions") } icon: { Image.app("repeat") }
                            }
                            Button { router.historyDestination = .tripBudgets } label: {
                                Label { Text("Tags & trip budgets") } icon: { Image.app("tag") }
                            }
                            Button { router.historyDestination = .recaps } label: {
                                Label { Text("Financial recaps") } icon: { Image.app("chart.bar") }
                            }
                        } label: {
                            Image.app("ellipsis.circle")
                                .accessibilityLabel(Text("More history views"))
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if isSelecting {
                        // The action bar sits above the floating navigation; its inset
                        // owns the clearance in selection mode, so no trailing List spacer.
                        bulkActionBar.padding(.bottom, tabBarClearance)
                    }
                }
                .confirmationDialog(
                    "Delete ^[\(selectedIDs.count) payment](inflect: true)?",
                    isPresented: $isBulkDeleteConfirmShown,
                    titleVisibility: .visible
                ) {
                    Button("Delete selected", role: .destructive) {
                        let outcome = store.bulkDeletePaymentsDetailed(paymentIDs: selectedIDs)
                        if outcome.updated > 0 { deletedCount += 1 }
                        reportBulkOutcome(outcome)
                        selectionMode = .browsing
                    }
                } message: {
                    Text("Selected personal payments will be removed and any paid bills they settled will reopen.")
                }
                .alert("Bulk update", isPresented: Binding { bulkFeedbackMessage != nil } set: { if !$0 { bulkFeedbackMessage = nil } }) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(bulkFeedbackMessage ?? "")
                }
                .navigationDestination(item: Binding(get: { router.historyDestination }, set: { router.historyDestination = $0 })) { destination in
                    switch destination {
                    case .charts:
                        ChartsView(initialCustomRange: dateRange)
                            .navigationTransition(.zoom(sourceID: "history.charts", in: chartsZoom))
                    case .spendingCalendar:
                        SpendingCalendarView { day in
                            dateRange = HistoryDateRange(start: day, end: day)
                            searchText = ""
                            tokens = []
                            filter = .all
                            jumpedDay = nil
                            router.historyDestination = nil
                        }
                    case .recaps:
                        FinancialRecapsView()
                    case .recurringSuggestions:
                        RecurringSuggestionsView()
                    case .tripBudgets:
                        TripBudgetsView()
                    }
                }
                .sheet(item: $sheet) { current in
                    FinanceRevealGate {
                        switch current {
                        case .importFile:
                            ImportSheet()
                        case .edit(let payment):
                            AddPaymentSheet(editing: payment)
                        }
                    }
                }
                .haptic(.impact(weight: .medium), trigger: deletedCount)
                .haptic(.selection, trigger: jumpedDay) { _, new in new != nil }
                .onChange(of: router.tabRetapEvent) { _, event in
                    guard event?.tab == .history else { return }
                    if router.historyDestination != nil {
                        router.historyDestination = nil
                    } else if let top = sections.first?.day {
                        withAnimation(reduceMotion ? nil : .appSmooth) {
                            proxy.scrollTo(top, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    /// A secondary action beside the filters, not competing with the navigation title.
    private var selectionButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .appSnappy) {
                selectionMode = isSelecting ? .browsing : .selecting([])
            }
        } label: {
            Label {
                Text(isSelecting ? "Done" : "Select")
            } icon: {
                Image.app(isSelecting ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(isSelecting ? Palette.violetText : Palette.iron)
            }
            .labelStyle(.iconOnly)
            .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableAction)
        .accessibilityLabel(isSelecting ? Text("Done") : Text("Select"))
        .accessibilityAddTraits(isSelecting ? .isSelected : [])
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
                    .buttonStyle(.pressableAction)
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

    private func interpretedSearchChips(_ conditions: [NaturalLanguageSearchParser.Condition]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(conditions) { condition in
                    Button {
                        withAnimation(reduceMotion ? nil : .appSnappy) {
                            _ = dismissedSearchConditionIDs.insert(condition.id)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(conditionLabel(condition))
                                .font(.medeo(13, weight: .semibold, relativeTo: .caption))
                            Image.app("xmark")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(Palette.violetText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Palette.lavender, in: .capsule)
                        .frame(minHeight: Metrics.minTapTarget)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressableAction)
                    .accessibilityLabel(Text("Remove filter \(conditionLabel(condition))"))
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollEdgeFade()
        .containerScrollMargins()
        .fixedSize(horizontal: false, vertical: true)
    }

    private func conditionLabel(_ condition: NaturalLanguageSearchParser.Condition) -> String {
        switch condition {
        case .category(let cat):
            return store.categoryName(cat, locale: locale)
        case .kind(let kind):
            return AppLanguage.localized(kind.title, locale: locale)
        case .dateRange(_, let label):
            return label
        case .currency(let code):
            return code
        case .amount(let amt):
            switch amt {
            case .greaterThan(let v): return AppLanguage.localized("≥ \(v.description)", locale: locale)
            case .lessThan(let v): return AppLanguage.localized("≤ \(v.description)", locale: locale)
            case .between(let a, let b): return "\(a.description)–\(b.description)"
            }
        }
    }

    private func subtitle(for sections: [DaySection]) -> String {
        guard let dateRange else { return "" }
        let rangeText = dateRange.formatted(calendar: store.calendar, now: store.now, locale: locale)
        guard !maskBalances, filter == .all || filter == .moneyOut else { return rangeText }
        let out = sections.reduce(0) { $0.addingClamped($1.totalOut.minorUnits) }
        let total = Money(minorUnits: out, currencyCode: store.currencyCode).formatted(locale: locale)
        return AppLanguage.localized("\(rangeText) · \(total) out", locale: locale)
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
        withAnimation(reduceMotion ? nil : .appSmooth) {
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

    private func toggleSelection(_ id: Payment.ID) {
        var ids = selectedIDs
        if ids.contains(id) {
            ids.remove(id)
        } else {
            ids.insert(id)
        }
        selectionMode = .selecting(ids)
    }

    private func reportBulkOutcome(_ outcome: BulkEditOutcome) {
        if outcome.failed {
            bulkFeedbackMessage = AppLanguage.localized("Couldn't save changes. Your previous records were kept unchanged.", locale: locale)
        } else if outcome.skipped > 0 {
            if outcome.updated > 0 {
                bulkFeedbackMessage = AppLanguage.localized("Updated \(outcome.updated) and skipped \(outcome.skipped) ineligible records (transfers, shared payments, or mismatched currencies).", locale: locale)
            } else {
                bulkFeedbackMessage = AppLanguage.localized("Skipped \(outcome.skipped) ineligible records (transfers, shared payments, or mismatched currencies).", locale: locale)
            }
        }
    }

    private var bulkActionBar: some View {
        HStack(spacing: 12) {
            Text("^[\(selectedIDs.count) selected](inflect: true)")
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            Spacer()
            Menu {
                ForEach(store.categories(isIncome: false)) { category in
                    Button {
                        let outcome = store.bulkReassignCategoryDetailed(paymentIDs: selectedIDs, to: category)
                        reportBulkOutcome(outcome)
                        selectionMode = .browsing
                    } label: {
                        Label { Text(store.categoryName(category, locale: locale)) } icon: { Image.app(store.categorySymbol(category)) }
                    }
                }
            } label: {
                Label { Text("Category") } icon: { Image.app("tag") }
            }
            .disabled(selectedIDs.isEmpty || store.isWriteBlocked)

            Menu {
                ForEach(store.activeCards) { card in
                    Button(card.name) {
                        let outcome = store.bulkReassignCardDetailed(paymentIDs: selectedIDs, to: card.id)
                        reportBulkOutcome(outcome)
                        selectionMode = .browsing
                    }
                }
            } label: {
                Label { Text("Account") } icon: { Image.app("creditcard") }
            }
            .disabled(selectedIDs.isEmpty || store.isWriteBlocked)

            Button(role: .destructive) {
                isBulkDeleteConfirmShown = true
            } label: {
                Label { Text("Delete") } icon: { Image.app("trash") }
            }
            .disabled(selectedIDs.isEmpty || store.isWriteBlocked)
        }
        .font(.medeo(14, weight: .semibold, relativeTo: .subheadline))
        .padding(.horizontal, Metrics.groupedHorizontal)
        .padding(.vertical, 10)
        .background(Palette.paper, in: .capsule)
        .padding(.horizontal, Metrics.groupedHorizontal)
        .padding(.bottom, 8)
    }
}

#Preview {
    HistoryView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
}
