import SwiftUI

/// The big ring: how much of today's money is left, with the amount inside.
/// The amount rolls digit by digit (`numericText`) and shrinks to fit any width.
struct SpendRingView: View {
    let allowance: DailyAllowance
    let currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        ZStack {
            Circle()
                .stroke(Palette.lavender, lineWidth: Metrics.ringLineWidth)

            Circle()
                .trim(from: 0, to: allowance.ringProgress)
                .stroke(ringColor, style: StrokeStyle(lineWidth: Metrics.ringLineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.appSmooth, value: allowance.ringProgress)

            VStack(spacing: 4) {
                Text(allowance.isOver ? "You're over today" : "You can spend today")
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                    // Two states blend into one morph instead of a hard swap.
                    .id(allowance.isOver)
                    .transition(.blurReplace)

                Text(amountText)
                    .font(.heroAmount)
                    .foregroundStyle(allowance.isOver ? Palette.over : Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
                    .rollingNumber(allowance.remainingToday)
            }
            .padding(.horizontal, Metrics.ringLineWidth + 20)
            .animation(.appSmooth, value: allowance.isOver)
        }
        .frame(maxWidth: Metrics.ringMaxSize)
        .aspectRatio(1, contentMode: .fit)
        .padding(.horizontal, 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(allowance.isOver ? Text("Over today by \(amountText)") : Text("You can spend \(amountText) today"))
    }

    private var amountText: String {
        Money(minorUnits: abs(allowance.remainingToday), currencyCode: currencyCode).formatted(locale: locale)
    }

    private var ringColor: Color {
        allowance.isOver ? Palette.over : Palette.violet
    }
}

#Preview {
    SpendRingView(allowance: DailyAllowance(dailyAmount: 5_385, spentToday: 1_200, daysLeft: 13, tomorrowAmount: nil), currencyCode: "GBP")
}
