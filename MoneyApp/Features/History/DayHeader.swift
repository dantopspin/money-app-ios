import SwiftUI

/// "Today", "Yesterday", then "Monday 24 November". Day total on the trailing side,
/// or underneath when the text is too big to share a line.
struct DayHeader: View {
    let day: Date
    let total: Money
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                title
                Spacer()
                amount
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                amount
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: Text {
        if calendar.isDateInToday(day) {
            Text("Today")
        } else if calendar.isDateInYesterday(day) {
            Text("Yesterday")
        } else {
            Text(day, format: .dateTime.weekday(.wide).day().month())
        }
    }

    private var amount: some View {
        Text(total.formatted(locale: locale))
            .monospacedDigit()
            .rollingNumber(total.minorUnits)
    }
}
