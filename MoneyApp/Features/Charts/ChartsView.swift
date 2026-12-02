import Charts
import SwiftUI

/// Understand a period. Step back through earlier periods with ‹ ›.
/// Pushed from Today's header (the chart button), so it has no stack of its own.
/// Averages use tracked days only; comparisons wait for 7 tracked days and 10 payments.
struct ChartsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset = 0
    @State private var customRange: HistoryDateRange?

    init(initialCustomRange: HistoryDateRange? = nil) {
        _customRange = State(initialValue: initialCustomRange)
    }

    var body: some View {
        let model = ChartsModel(store: store, offset: offset, customRange: customRange)

        List {
            Section {
                PeriodSummary(model: model, currencyCode: store.currencyCode)
            }

            if model.categorySlices.isEmpty {
                ContentUnavailableView(
                    "Nothing to chart yet",
                    systemImage: "chart.pie",
                    description: Text(model.isCurrentCycle ? "Charts fill in as you add payments." : "No payments in this period.")
                )
            } else {
                Section("What for") {
                    CategoryDonut(slices: model.categorySlices, currencyCode: store.currencyCode)
                }

                Section("Each day") {
                    DailyBars(
                        days: model.dailyTotals,
                        dailyAllowance: model.isCurrentCycle ? store.allowance.dailyAmount : model.dailyAverage,
                        currencyCode: store.currencyCode,
                        referenceLabel: model.isCurrentCycle ? "Daily number" : "Daily average"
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
        .softTopEdge()
        .navigationTitle("Charts")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if customRange != nil {
                    Button("This cycle") {
                        withAnimation(reduceMotion ? .appSmooth : .appSnappy) {
                            customRange = nil
                            offset = 0
                        }
                    }
                } else {
                    Button("Earlier period", systemImage: "chevron.backward") { offset -= 1 }
                        .disabled(!hasEarlierPayments(before: model.interval.start))
                    Button("Later period", systemImage: "chevron.forward") { offset += 1 }
                        .disabled(offset >= 0)
                }
            }
        }
        .haptic(.selection, trigger: offset)
        .haptic(.selection, trigger: customRange)
    }

    private func hasEarlierPayments(before date: Date) -> Bool {
        store.payments.contains { $0.date < date }
    }
}

#Preview {
    NavigationStack { ChartsView() }
        .environment(MoneyStore.sample())
}
