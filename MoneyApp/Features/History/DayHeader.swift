import SwiftUI

struct DayHeader: View {
    let day: Date
    let total: Money
    @Environment(\.locale) private var locale

    var body: some View {
        HStack {
            Text(day, format: .dateTime.weekday(.wide).day().month())
            Spacer()
            Text(total.formatted(locale: locale))
                .monospacedDigit()
        }
    }
}
