import SwiftUI

/// Amount, shop, where it came from, suggested what for, and a "Maybe a copy" warning.
/// Buttons: Looks right · Fix it · Not mine. Swipes do the same.
struct CheckItemRow: View {
    let item: CheckItem
    let confirm: @MainActor () -> Void
    let fix: @MainActor () -> Void
    let reject: @MainActor () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            HStack(spacing: Metrics.rowSpacing) {
                CategoryIcon(systemImage: item.suggestedCategory.systemImage)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.merchant)
                        .font(.rowTitle)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                    Label { Text(item.source.title) } icon: { Image.app(item.source.systemImage) }
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                }

                Spacer(minLength: 8)

                Text(item.amount.formatted(locale: locale))
                    .font(.rowValue)
                    .lineLimit(1)
            }

            if item.isMaybeDuplicate {
                Label("Maybe a copy", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.careText)
            }

            HStack(spacing: 8) {
                Button("Looks right", action: confirm)
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.ink)
                Button("Fix it", action: fix)
                    .buttonStyle(.bordered)
                Spacer()
                Button("Not mine", role: .destructive, action: reject)
                    .buttonStyle(.borderless)
            }
            .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
            .controlSize(.small)
        }
        .padding(.vertical, 6)
        .swipeActions(edge: .trailing) {
            Button("Not mine", systemImage: "xmark", role: .destructive, action: reject)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Looks right", systemImage: "checkmark", action: confirm)
                .tint(Palette.ok)
        }
    }
}
