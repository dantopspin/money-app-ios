import SwiftUI

struct SpendingToolsRow: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    let zoom: Namespace.ID
    let openPreview: () -> Void
    let openRecap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
            if !store.allowance.isEstimate, store.plan.contains(store.now) {
                let forecast = store.forecast
                if forecast.afterBills < 0 || (!forecast.isEarlyGuess && forecast.projectedLeft < 0) {
                    Button(action: openPreview) {
                        VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                            Text(forecast.afterBills < 0 ? "Plan shortfall after bills" : "At this pace you may run short")
                                .font(.rowTitle)
                            let gap = forecast.afterBills < 0 ? forecast.afterBills : forecast.projectedLeft
                            Text(Money(minorUnits: gap, currencyCode: store.currencyCode).magnitude.formatted(locale: locale))
                                .monospacedDigit()
                        }
                        .foregroundStyle(Palette.careText)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
                    }
                    .buttonStyle(.pressableAction)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Metrics.rowSpacing) { actions }.fixedSize()
                VStack(alignment: .leading, spacing: 0) { actions }
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Button(action: openPreview) {
            Text("What if I spend…").font(.rowTitle).frame(minHeight: Metrics.minTapTarget)
        }
        if !store.payments.isEmpty {
            Button(action: openRecap) {
                Text("Weekly recap").font(.rowTitle).frame(minHeight: Metrics.minTapTarget)
            }
            .matchedTransitionSource(id: ZoomSource.recap, in: zoom)
        }
    }
}

struct SpendingPreviewSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @FocusState private var focused: Bool

    private var preview: SpendingPreview? {
        // Reject partially parsed or over-precise input instead of showing stale
        // results from the last valid keystroke. Accept either decimal keyboard.
        let raw = amount.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard raw.count <= 24, raw.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." }),
              raw.filter({ $0 == "." }).count <= 1,
              (raw.firstIndex(of: ".").map { raw[$0...].count - 1 } ?? 0) <= CurrencyInfo.fractionDigits(for: store.currencyCode),
              let major = Decimal(string: raw.isEmpty ? "0" : raw, locale: Locale(identifier: "en_US_POSIX")),
              let value = Money.checked(major: major, currencyCode: store.currencyCode),
              value.decimalValue == major else { return nil }
        return SpendingPreview(amount: value.minorUnits, allowance: store.allowance,
                               forecast: store.forecast, setAside: store.plan.setAside ?? 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Purchase amount", text: $amount)
                            .keyboardType(CurrencyKeyboard.type(for: store.currencyCode))
                            .focused($focused)
                            .font(.tileValue)
                        Text(store.currencyCode).foregroundStyle(Palette.iron)
                    }
                } footer: {
                    Text("Try a one-time purchase. Nothing will be saved.")
                }
                if store.allowance.isEstimate {
                    Text("Comparison unavailable: some exchange rates are missing.")
                } else if !store.plan.contains(store.now) {
                    Text("Preview unavailable outside the current plan.")
                } else if let preview {
                    Section {
                        row("Left today", preview.today)
                        if let tomorrow = preview.tomorrow {
                            row("Tomorrow’s allowance", tomorrow)
                        }
                        row("After bills and set-aside", preview.afterBills)
                    } footer: {
                        Text("Assumes no more spending today. Only recorded income counts.")
                    }
                    if preview.reserveAtRisk > 0 || preview.shortfall > 0 {
                        Section {
                            if preview.reserveAtRisk > 0 { row("Set-aside at risk", preview.reserveAtRisk) }
                            if preview.shortfall > 0 { row("Still needed after using set-aside", preview.shortfall) }
                        } header: { Text("Plan shortfall after bills") }
                    }
                    if preview.tomorrow != nil {
                        Section {
                            if let monthEnd = preview.monthEndLeft {
                                row("At month-end at this pace", monthEnd)
                            }
                            row("By payday at your current pace", preview.projectedLeft)
                            row("Average daily spending", store.forecast.everydayPace)
                        } footer: {
                            if store.forecast.isEarlyGuess {
                                Text("Early estimate based on less than a week of activity.")
                            }
                        }
                    }
                } else {
                    Text("Enter a valid amount for this currency.")
                }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle("What if I spend…")
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneButton { focused = false }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: store.currencyCode) { _, _ in amount = "" }
        }
    }

    private func row(_ label: LocalizedStringKey, _ units: Int) -> some View {
        let value = Money(minorUnits: units, currencyCode: store.currencyCode).formatted(locale: locale)
        return ViewThatFits(in: .horizontal) {
            HStack {
                // Fixed texts, flexible gap: amounts line up on the right edge.
                Text(label).fixedSize()
                Spacer()
                Text(value).font(.rowValue).monospacedDigit().fixedSize()
                    .foregroundStyle(units < 0 ? Palette.careText : Palette.ink)
            }
            VStack(alignment: .leading) {
                Text(label)
                Text(value).font(.rowValue).monospacedDigit()
                    .foregroundStyle(units < 0 ? Palette.careText : Palette.ink)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
