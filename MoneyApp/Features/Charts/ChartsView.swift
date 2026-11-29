import Charts
import SwiftUI

/// Understand a period. Step back through earlier periods with ‹ ›.
/// Averages use tracked days only; comparisons wait for 7 tracked days and 10 payments.
struct ChartsView: View {
    @Environment(MoneyStore.self) private var store
    @State private var offset = 0

    var body: some View {
        let model = ChartsModel(store: store, offset: offset)

        NavigationStack {
            List {
                Section {
                    PeriodSummary(model: model, currencyCode: store.currencyCode)
                }

                if model.categorySlices.isEmpty {
                    ContentUnavailableView(
                        "Nothing to chart yet",
                        systemImage: "chart.pie",
                        description: Text(offset == 0 ? "Charts fill in as you add payments." : "No payments in this period.")
                    )
                } else {
                    Section("What for") {
                        CategoryDonut(slices: model.categorySlices, currencyCode: store.currencyCode)
                    }

                    Section("Each day") {
                        DailyBars(
                            days: model.dailyTotals,
                            dailyAllowance: offset == 0 ? store.allowance.dailyAmount : model.dailyAverage,
                            currencyCode: store.currencyCode
                        )
                    }

                    Section("Highlights") {
                        InsightGrid(model: model, currencyCode: store.currencyCode)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .animation(.appSmooth, value: offset)
            .navigationTitle("Charts")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Earlier period", systemImage: "chevron.backward") { offset -= 1 }
                        .disabled(!hasEarlierPayments(before: model.interval.start))
                    Button("Later period", systemImage: "chevron.forward") { offset += 1 }
                        .disabled(offset >= 0)
                }
            }
            .haptic(.selection, trigger: offset)
        }
    }

    private func hasEarlierPayments(before date: Date) -> Bool {
        store.payments.contains { $0.date < date }
    }
}

#Preview {
    ChartsView()
        .environment(MoneyStore.sample())
}
