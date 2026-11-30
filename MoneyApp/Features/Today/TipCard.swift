import SwiftUI

/// One quiet tip. Real tips will come from the user's own data.
struct TipCard: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Bills come first")
                    .font(.rowTitle)
                Text("Your daily number already leaves room for rent, phone and gym.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
        } icon: {
            Image(systemName: "lightbulb")
                .foregroundStyle(Palette.violetText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Palette.lavender, in: .rect(cornerRadius: Metrics.cardRadius))
    }
}
