import SwiftUI

/// "Today", "Yesterday", then "Monday 24 November". Day total on the trailing side,
/// or underneath when the text is too big to share a line.
struct DayHeader: View {
    let day: Date
    let total: Money
    var today: Date = .now
    var calendar: Calendar = .current
    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var maskBalances = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                title
                Spacer()
                if total.minorUnits > 0 { amount }
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                if total.minorUnits > 0 { amount }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: Text {
        let startOfToday = calendar.startOfDay(for: today)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)
        if calendar.isDate(day, inSameDayAs: startOfToday) {
            return Text("Today")
        } else if let yesterday, calendar.isDate(day, inSameDayAs: yesterday) {
            return Text("Yesterday")
        } else if calendar.isDate(day, equalTo: startOfToday, toGranularity: .year) {
            return Text(day.formatted(.dateTime.weekday(.wide).day().month().locale(locale)))
        } else {
            return Text(day.formatted(.dateTime.weekday(.wide).day().month().year().locale(locale)))
        }
    }

    private var amount: some View {
        Text(maskBalances ? "••••••" : total.formatted(locale: locale))
            .accessibilityLabel(maskBalances ? Text("Hidden") : Text(total.formatted(locale: locale)))
            .monospacedDigit()
            .rollingNumber(maskBalances ? 0 : total.minorUnits)
    }
}
