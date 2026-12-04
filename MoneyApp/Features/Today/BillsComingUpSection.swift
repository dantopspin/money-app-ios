import SwiftUI

struct BillsComingUpSection: View {
    let bills: [Bill]
    var isMasked = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionHeader(title: "Bills coming up")

            GroupedCard {
                ForEach(bills) { bill in
                    BillRow(bill: bill, isMasked: isMasked)
                }
            } empty: {
                Text("No bills due before payday.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.groupedHorizontal)
                    .padding(.vertical, Metrics.groupedRowVertical)
            }
        }
    }
}
