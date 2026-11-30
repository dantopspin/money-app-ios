import SwiftUI

/// "£53.85 a day until payday · £12.00 spent today", or the over-budget message.
struct AllowanceCaption: View {
    let allowance: DailyAllowance
    let currencyCode: String
    let daysUntilPayday: Int
    @Environment(\.locale) private var locale

    var body: some View {
        ZStack {
            // Two states blend into one morph (blur crossfade) instead of a hard swap.
            if allowance.isOver, let tomorrow = allowance.tomorrowAmount {
                Text("Tomorrow you can spend \(format(tomorrow)).")
                    .transition(.blurReplace)
            } else {
                Text("\(format(allowance.dailyAmount)) a day until payday · \(format(allowance.spentToday)) spent today")
                    .transition(.blurReplace)
            }
        }
        .animation(.appSmooth, value: allowance.isOver)
        .font(.rowDetail)
        .foregroundStyle(Palette.iron)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func format(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: currencyCode).formatted(locale: locale)
    }
}
