import SwiftUI

/// Compact single-column confirmation snippet shown by iOS when immediate
/// Apple Pay review is active. System chrome owns the confirmation/cancel buttons.
struct ApplePayConfirmationSnippet: View {
    let amount: Money
    let merchant: String
    let categoryName: String
    let accountName: String
    let captureDate: Date
    let locale: Locale

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            HStack(spacing: Metrics.rowTextSpacing) {
                Text("Koppi")
                    .font(.caption)
                    .foregroundStyle(Palette.violetText)
                Text("·")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
                    .accessibilityHidden(true)
                Text("New expense")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
            .accessibilityElement(children: .combine)

            Text(amount.formatted(locale: locale))
                .font(.screenValue)
                .foregroundStyle(Palette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                if !merchant.isEmpty {
                    detailRow(title: "Merchant", value: merchant)
                }
                detailRow(title: "Category", value: categoryName)
                detailRow(title: "Account", value: accountName)
                detailRow(
                    title: "Date",
                    value: captureDate.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(locale))
                )
            }

            Text("Proposed expense — confirm to save in Koppi.")
                .font(.caption)
                .foregroundStyle(Palette.iron)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Metrics.rowTextSpacing)
        .environment(\.locale, locale)
    }

    private func detailRow(title: LocalizedStringResource, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.rowSpacing) {
            Text(title)
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            Spacer(minLength: Metrics.rowTextSpacing)
            Text(value)
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
