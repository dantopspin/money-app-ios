import Charts
import SwiftUI

/// Understand the period. Averages use tracked days only; comparisons wait for
/// 7 tracked days and 10 payments.
struct ChartsView: View {
    @Environment(MoneyStore.self) private var store

    var body: some View {
        let model = ChartsModel(store: store)

        NavigationStack {
            List {
                if model.categorySlices.isEmpty {
                    ContentUnavailableView(
                        "Nothing to chart yet",
                        systemImage: "chart.pie",
                        description: Text("Charts fill in as you add payments.")
                    )
                } else {
                    Section("What for") {
                        CategoryDonut(slices: model.categorySlices, currencyCode: store.currencyCode)
                    }

                    Section("Each day") {
                        DailyBars(days: model.dailyTotals, dailyAllowance: store.allowance.dailyAmount, currencyCode: store.currencyCode)
                    }

                    Section("Highlights") {
                        if model.hasEnoughForInsights {
                            InsightRows(model: model, currencyCode: store.currencyCode)
                        } else {
                            Label("Early guess: highlights show after 7 days and 10 payments.", systemImage: "hourglass")
                                .font(.rowDetail)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Charts")
        }
    }
}

#Preview {
    ChartsView()
        .environment(MoneyStore.sample())
}
