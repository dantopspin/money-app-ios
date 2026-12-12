import SwiftUI

/// One quiet tip based on the bills that the current plan reserves.
struct TipCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    var dismiss: () -> Void = {}
    var body: some View {
        HStack(alignment: .top) {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Bills come first")
                    .font(.rowTitle)
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
        } icon: {
            Image.app("lightbulb")
                .foregroundStyle(Palette.violetText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) {
                Image.app("xmark")
                    .foregroundStyle(Palette.iron)
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
            }
            .buttonStyle(.pressableAction)
            .accessibilityLabel(Text("Dismiss tip"))
        }
        .padding()
        .background(Palette.lavender, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    private var detail: String {
        let names = store.upcomingBills.filter { $0.dueDate < store.plan.end && !$0.isValuationPending(planCurrency: store.currencyCode) }.map(\.name)
        guard !names.isEmpty else { return AppLanguage.localized("Add your bills so your daily number can leave room for them first.", locale: locale) }
        let list = names.formatted(.list(type: .and).locale(locale))
        return AppLanguage.localized("Your daily number leaves room for \(list).", locale: locale)
    }
}
