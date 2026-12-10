import Charts
import SwiftUI

/// Understand a period. Step back through earlier periods with ‹ ›.
/// Pushed from Today's header (the chart button), so it has no stack of its own.
/// Averages use tracked days only; comparisons wait for 7 tracked days and 10 payments.
struct ChartsView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("charts.categoryMode") private var mode: CategoryChartMode = .circular
    @State private var selectedCategory: SpendCategory?
    @Namespace private var modeSelection
    @State private var offset = 0
    @State private var customRange: HistoryDateRange?

    init(initialCustomRange: HistoryDateRange? = nil) {
        _customRange = State(initialValue: initialCustomRange)
    }

    var body: some View {
        if maskBalances {
            MaskedFinanceView(title: "Charts")
        } else {
            unmaskedContent
        }
    }

    @ViewBuilder
    private var unmaskedContent: some View {
        let model = store.chartsModel(offset: offset, customRange: customRange)

        List {
            Section {
                PeriodSummary(model: model, currencyCode: store.currencyCode)
            }

            if model.categorySlices.isEmpty {
                if model.unvaluedCount > 0 {
                    ContentUnavailableView(
                        "Waiting for exchange rates",
                        systemImage: "arrow.triangle.2.circlepath",
                        description: Text("Foreign-currency spending in this period will appear once exchange rates are available.")
                    )
                } else {
                    ContentUnavailableView(
                        "No spending data yet",
                        systemImage: "chart.pie",
                        description: Text(model.isCurrentCycle ? "Charts fill in as you add payments." : "No payments in this period.")
                    )
                }
            } else {
                Section {
                    CategoryBreakdownCard(slices: model.categorySlices, currencyCode: store.currencyCode, mode: mode, selectedCategory: $selectedCategory)
                } header: {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            Text("Spending by category")
                            Spacer()
                            modePicker
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Spending by category")
                            modePicker
                        }
                    }
                }

                Section("Daily spending") {
                    if model.dailyTotals.isEmpty {
                        Text("No everyday spending in this period. Bills are included in the category breakdown above.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.iron)
                            .padding(.vertical, 8)
                    } else {
                        DailyBars(
                            days: model.dailyTotals,
                            dailyAllowance: model.isCurrentCycle ? store.allowance.dailyAmount : model.dailyAverage,
                            currencyCode: store.currencyCode,
                            referenceLabel: model.isCurrentCycle ? "Daily number" : "Daily average"
                        )
                    }
                }

                Section("Highlights") {
                    InsightGrid(model: model, currencyCode: store.currencyCode)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                            #if DEBUG
                            LayoutGeometryProbe.chartsFinalCardFrame = frame
                            #endif
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            TabBarPushedListClearance()
        }
        .tabBarIndicatorClearance()
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("charts.list")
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
        .onChange(of: model.categorySlices, initial: true) {
            selectedCategory = ChartsModel.validSelection(selectedCategory, in: model.categorySlices)
        }
        .haptic(.selection, trigger: mode)
        .haptic(.selection, trigger: offset)
        .haptic(.selection, trigger: customRange)
    }

    private var modePicker: some View {
        HStack(spacing: 0) {
            ForEach(CategoryChartMode.allCases) { option in
                Button {
                    withAnimation(reduceMotion ? .appSmooth : .appSnappy) { mode = option }
                } label: {
                    Image.app(option.icon)
                        .foregroundStyle(mode == option ? Palette.inkInverse : Palette.ink)
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .background {
                            if mode == option {
                                if reduceMotion {
                                    Capsule().fill(Palette.ink).transition(.opacity)
                                } else {
                                    Capsule().fill(Palette.ink)
                                        .matchedGeometryEffect(id: "mode", in: modeSelection)
                                }
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(option.title))
                .accessibilityAddTraits(mode == option ? .isSelected : [])
            }
        }
        .background(Palette.bone, in: .capsule)
    }

    private func hasEarlierPayments(before date: Date) -> Bool {
        store.earliestPaymentDate.map { $0 < date } ?? false
    }
}

#Preview {
    NavigationStack { ChartsView() }
        .environment(MoneyStore.sample())
}
