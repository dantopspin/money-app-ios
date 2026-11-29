import SwiftUI

/// "By payday you'll have £X", marked "Early guess" before 7 tracked days.
struct ForecastRow: View {
    let forecast: PaydayForecast
    let currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(forecast.isOnTrack ? "By payday you'll have" : "By payday you'll be over by")
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
                if forecast.isEarlyGuess {
                    Text("Early guess")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Palette.lavender, in: .capsule)
                }
            }
            Text(Money(minorUnits: abs(forecast.projectedLeft), currencyCode: currencyCode).formatted(locale: locale))
                .font(.medeo(28, weight: .semibold, relativeTo: .title))
                .foregroundStyle(forecast.isOnTrack ? Palette.ink : Palette.over)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
