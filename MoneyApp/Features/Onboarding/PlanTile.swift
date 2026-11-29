import StoreKit
import SwiftUI

/// "Yearly · £29.99 a year · £2.50 a month". All values from StoreKit.
struct PlanTile: View {
    let product: Product
    let isSelected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(product.displayName)
                        .font(.rowTitle)
                        .foregroundStyle(Palette.ink)
                    Text("\(product.displayPrice) \(product.periodText)")
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let perMonth = product.monthlyEquivalent {
                    Text("\(perMonth) a month")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Palette.lavender, in: .capsule)
                        .foregroundStyle(Palette.violetText)
                }
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Palette.violetText : Palette.ash)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(isSelected ? Palette.lavender.opacity(0.6) : Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.tileRadius)
                    .strokeBorder(isSelected ? Palette.violetLine : .clear, lineWidth: 1.5)
            }
            .contentShape(.rect(cornerRadius: Metrics.tileRadius))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
