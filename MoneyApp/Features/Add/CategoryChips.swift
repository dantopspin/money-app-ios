import SwiftUI

/// "What for" chips. Horizontal scroll that runs edge to edge. A chip picked
/// for you from the note carries a small sparkle until you pick another.
struct CategoryChips: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Binding var selection: SpendCategory
    var options: [SpendCategory] = SpendCategory.spending
    var suggested: SpendCategory?
    var onSelect: ((SpendCategory) -> Void)? = nil

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(options) { category in
                    Button {
                        if let onSelect { onSelect(category) } else { selection = category }
                    } label: {
                        // 36 pt pill (19.5 pt line + 8.25 pt above and below), 44 pt tap area.
                        PillLabel(verbatim: store.categoryName(category, locale: locale), systemImage: store.categorySymbol(category), vertical: 8.25)
                            .overlay(alignment: .topTrailing) {
                                if isSuggested(category) {
                                    Image.app("sparkle")
                                        .font(.caption2)
                                        .padding(4)
                                        .accessibilityHidden(true)
                                }
                            }
                            .foregroundStyle(selection == category ? Palette.inkInverse : Palette.ink)
                            .background(selection == category ? Palette.ink : Palette.paper, in: .capsule)
                            .frame(minHeight: Metrics.minTapTarget)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressableAction)
                    .accessibilityAddTraits(selection == category ? .isSelected : [])
                    .accessibilityHint(isSuggested(category) ? Text("Suggested from your note") : Text(""))
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeFade()
        .containerScrollMargins()
    }

    private func isSuggested(_ category: SpendCategory) -> Bool {
        suggested == category && selection == category
    }
}
