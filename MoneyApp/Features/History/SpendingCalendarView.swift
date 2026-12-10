import SwiftUI

struct SpendingCalendarView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var offset = 0
    let selectDay: (Date) -> Void

    var body: some View {
        let calendar = store.calendar
        let current = calendar.dateInterval(of: .month, for: store.now)
        let date = calendar.date(byAdding: .month, value: offset, to: current?.start ?? store.now) ?? store.now
        let month = calendar.dateInterval(of: .month, for: date)
        List {
            Section {
                HStack {
                    Button { offset -= 1 } label: {
                        Image.app("chevron.backward").frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                    }
                    .accessibilityLabel(Text("Earlier period"))
                    .disabled(offset <= -120)
                    Spacer()
                    Text(date.formatted(.dateTime.month(.wide).year().locale(locale)))
                        .font(.rowTitle)
                    Spacer()
                    Button { offset += 1 } label: {
                        Image.app("chevron.forward").frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                    }
                    .accessibilityLabel(Text("Later period"))
                    .disabled(offset >= 11)
                }
                if let month {
                    monthContent(month, calendar: calendar)
                }
            } footer: {
                Text("Daily totals include recorded spending only. Dots mark unpaid bills; payday marks the current cycle end.")
            }
            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .softTopEdge()
        .nativeInteractivePop()
        .navigationTitle("Spending calendar")
    }

    private func monthContent(_ month: DateInterval, calendar: Calendar) -> some View {
        let days = EverydayInsights.monthDays(month, calendar: calendar)
        let spending = Dictionary(grouping: store.payments.filter { $0.isSpending && $0.date >= month.start && $0.date < month.end }) {
            calendar.startOfDay(for: $0.date)
        }
        let bills = Set(UpcomingBillsCalendar.days(bills: store.bills, month: month, today: store.startOfToday, calendar: calendar).map(\.date))
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return VStack(spacing: Metrics.rowTextSpacing) {
            if !dynamicTypeSize.isAccessibilitySize {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0)), count: 7)) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(symbols[(calendar.firstWeekday - 1 + index) % 7])
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0)), count: dynamicTypeSize.isAccessibilitySize ? 1 : 7)) {
                ForEach(days.indices, id: \.self) { index in
                    if let day = days[index] {
                        let records = spending[day] ?? []
                        let total = records.compactMap { EverydayInsights.frozenValue($0, currency: store.currencyCode) }.reduce(0) { $0.addingClamped($1) }
                        let incomplete = records.contains { EverydayInsights.frozenValue($0, currency: store.currencyCode) == nil }
                        let payday = calendar.isDate(day, inSameDayAs: store.plan.end)
                        Button { selectDay(day) } label: {
                            VStack(spacing: Metrics.rowTextSpacing) {
                                Text(day.formatted(.dateTime.day().locale(locale))).font(.rowTitle)
                                if total > 0 {
                                    Text(maskBalances ? "•••" : Money(minorUnits: total, currencyCode: store.currencyCode).compactFormatted(locale: locale))
                                        .font(.caption)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.65)
                                }
                                if incomplete { Image.app("exclamationmark.circle").accessibilityLabel(Text("Incomplete totals")) }
                                if bills.contains(day) { Image.app("circle.fill").font(.caption).accessibilityLabel(Text("Upcoming bills")) }
                                if payday { Image.app("calendar").accessibilityLabel(Text("Payday")) }
                            }
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                            .background(total > 0 && !maskBalances ? Palette.lavender.opacity(0.35) : Palette.paper, in: .rect(cornerRadius: Metrics.chipRadius))
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(Text(day.formatted(.dateTime.weekday(.wide).day().month().locale(locale))))
                        .accessibilityValue(maskBalances ? Text("Hidden") : Text(Money(minorUnits: total, currencyCode: store.currencyCode).formatted(locale: locale)))
                        .disabled(day > store.startOfToday)
                    } else if !dynamicTypeSize.isAccessibilitySize {
                        Color.clear.frame(minHeight: Metrics.minTapTarget).accessibilityHidden(true)
                    }
                }
            }
        }
    }
}
