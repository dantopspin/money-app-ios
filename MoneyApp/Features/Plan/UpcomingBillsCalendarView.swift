import SwiftUI

/// A month-by-month agenda, separate from the current cycle's actual obligations.
struct UpcomingBillsCalendarView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var monthOffset = 0

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Upcoming bills")
        } else {
            unmaskedContent
        }
    }

    @ViewBuilder
    private var unmaskedContent: some View {
        let month = UpcomingBillsCalendar.month(offset: monthOffset, today: store.startOfToday, calendar: store.calendar)
        let days = month.map {
            UpcomingBillsCalendar.days(bills: store.bills, month: $0, today: store.startOfToday, calendar: store.calendar)
        } ?? []
        let overdue = monthOffset == 0
            ? UpcomingBillsCalendar.overdue(bills: store.bills, today: store.startOfToday, calendar: store.calendar)
            : []
        List {
            Section {
                Picker("Month", selection: $monthOffset) {
                    ForEach(0..<12, id: \.self) { offset in
                        if let interval = UpcomingBillsCalendar.month(offset: offset, today: store.startOfToday, calendar: store.calendar) {
                            Text(interval.start.formatted(.dateTime.month(.wide).year().locale(locale)))
                                .tag(offset)
                        }
                    }
                }
                .frame(minHeight: Metrics.minTapTarget)
            } footer: {
                Text("Projected renewals are estimates. Viewing this calendar does not create bills.")
            }
            if !overdue.isEmpty {
                Section("Overdue") {
                    ForEach(overdue) { day in
                        Text(dateTitle(day.date))
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                        ForEach(day.entries) { entry in
                            row(entry)
                        }
                    }
                }
            }
            if days.isEmpty && overdue.isEmpty {
                Section {
                    AppEmptyState(title: "No unpaid bills this month.", description: "Use the month picker to view upcoming obligations.", symbol: "calendar")
                }
                .listRowBackground(Color.clear)
            }
            ForEach(days) { day in
                Section {
                    ForEach(day.entries) { entry in
                        row(entry)
                    }
                } header: {
                    Text(dateTitle(day.date))
                }
            }
            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .softTopEdge()
        .nativeInteractivePop()
        .navigationTitle("Upcoming bills")
    }

    private func dateTitle(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale))
    }

    private func row(_ entry: UpcomingBillsCalendar.Entry) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.rowTextSpacing))
            : AnyLayout(HStackLayout(spacing: Metrics.rowSpacing))
        return layout {
            VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                Label { Text(entry.bill.name) } icon: { Image.app(entry.bill.systemImage) }
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                Text(entry.isProjected ? LocalizedStringKey("Projected renewal") : LocalizedStringKey("Scheduled bill"))
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Text(entry.bill.amount.formatted(locale: locale))
                .font(.rowValue)
                .foregroundStyle(Palette.ink)
        }
        .frame(minHeight: Metrics.minTapTarget)
        .accessibilityElement(children: .combine)
    }
}
