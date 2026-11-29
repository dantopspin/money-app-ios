import SwiftUI

struct BillsComingUpSection: View {
    let bills: [Bill]

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            SectionHeader(title: "Bills coming up")

            VStack(spacing: 0) {
                if bills.isEmpty {
                    Text("No bills due before payday.")
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                } else {
                    ForEach(bills) { bill in
                        BillRow(bill: bill)
                        if bill.id != bills.last?.id {
                            Divider().padding(.leading, 60)
                        }
                    }
                }
            }
            .background(Palette.bone, in: .rect(cornerRadius: Metrics.cardRadius))
        }
    }
}
