import SwiftUI

struct InsightRows: View {
    let model: ChartsModel
    let currencyCode: String
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        if let biggest = model.biggestDay {
            LabeledContent {
                Text(Money(minorUnits: biggest.total, currencyCode: currencyCode).formatted(locale: locale))
            } label: {
                Text("Biggest day")
                Text(biggest.day, format: .dateTime.weekday(.wide).day().month())
            }
        }

        LabeledContent("Spent at the weekend") {
            Text(model.weekendShare(calendar: calendar), format: .percent.precision(.fractionLength(0)))
        }
    }
}
