import SwiftUI

/// Plan amount, how much is spent, and a pace bar ("On track" / "Spending fast").
struct PlanSummary: View {
    let limit: Money
    let spent: Money
    let forecast: PaydayForecast
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            Text("This period's plan")
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)

            Text(limit.formatted(locale: locale, showsFraction: false))
                .font(.screenValue)
                .lineLimit(1)
                .minimumScaleFactor(0.5)

            ProgressView(value: fraction)
                .tint(forecast.isOnTrack ? Palette.violet : Palette.care)

            HStack {
                Label(forecast.isOnTrack ? "On track" : "Spending fast",
                      systemImage: forecast.isOnTrack ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(forecast.isOnTrack ? Palette.ok : Palette.careText)
                Spacer()
                Text("\(spent.formatted(locale: locale)) spent")
                    .foregroundStyle(Palette.iron)
            }
            .font(.rowDetail)
        }
        .padding(.vertical, 6)
    }

    private var fraction: Double {
        guard limit.minorUnits > 0 else { return 0 }
        return min(1, max(0, Double(spent.minorUnits) / Double(limit.minorUnits)))
    }
}
