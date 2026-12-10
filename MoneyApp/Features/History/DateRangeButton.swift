import SwiftUI

/// The History date filter. Draft changes stay local until Apply is confirmed.
struct DateRangeButton: View {
    @Binding var range: HistoryDateRange?
    let today: Date
    var cycle: HistoryDateRange? = nil

    @Environment(\.calendar) private var calendar
    @State private var isPresented = false
    @Namespace private var namespace

    var body: some View {
        Button(range == nil ? "Dates" : "Dates, filtered", systemImage: range == nil ? "calendar" : "calendar.badge.checkmark") {
            isPresented = true
        }
        .matchedTransitionSource(id: "dates", in: namespace)
        .accessibilityValue(range.map { Text($0.formatted(calendar: calendar, now: today)) } ?? Text("All dates"))
        .sheet(isPresented: $isPresented) {
            DateRangeForm(range: $range, today: today, cycle: cycle)
                .presentationDetents([.large])
                .navigationTransition(.zoom(sourceID: "dates", in: namespace))
        }
        .haptic(.selection, trigger: isPresented)
    }
}

private struct DateRangeForm: View {
    @Binding var range: HistoryDateRange?
    let today: Date
    let cycle: HistoryDateRange?
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HistoryDateRange?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(range: Binding<HistoryDateRange?>, today: Date, cycle: HistoryDateRange?) {
        _range = range
        self.today = today
        self.cycle = cycle
        _draft = State(initialValue: range.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(confirmationLabel)
                        .font(.rowDetail)
                        .foregroundStyle(Palette.iron)
                }
                Section("Show payments from") {
                    if let cycle {
                        presetButton("This cycle", value: cycle)
                    }
                    ForEach(HistoryDateRange.Preset.allCases) { preset in
                        presetButton(AppLanguage.localized(preset.title, locale: locale), value: preset.range(today: today, calendar: calendar))
                    }
                    DatePicker("From", selection: startBinding, in: ...today, displayedComponents: .date)
                    DatePicker("To", selection: endBinding, in: startBinding.wrappedValue...today, displayedComponents: .date)
                    Button("Show all dates", systemImage: "xmark.circle") { draft = nil }
                }
            }
            .navigationTitle("Dates")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton {
                        withAnimation(.appSnappy) { range = draft }
                        dismiss()
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            Text(dynamicTypeSize.isAccessibilitySize ? AppLanguage.localized("Apply", locale: locale) : compactConfirmationLabel)
                                .fixedSize()
                            Text("Apply")
                        }
                        .font(.caption)
                        .lineLimit(1)
                    }
                    .accessibilityLabel(Text(confirmationLabel))
                }
            }
        }
    }

    private var compactConfirmationLabel: String {
        HistoryDateRange.compactConfirmationLabel(for: draft, cycle: cycle, today: today, calendar: calendar, locale: locale)
    }

    private var confirmationLabel: String {
        HistoryDateRange.confirmationLabel(for: draft, cycle: cycle, today: today, calendar: calendar, locale: locale)
    }

    private func presetButton(_ title: String, value: HistoryDateRange) -> some View {
        Button {
            withAnimation(.appSnappy) { draft = value }
        } label: {
            HStack {
                Text(title)
                Spacer()
                if draft == value { Image.app("checkmark").accessibilityHidden(true) }
            }
            .foregroundStyle(draft == value ? Palette.violetText : Palette.ink)
        }
        .accessibilityAddTraits(draft == value ? .isSelected : [])
    }

    private var current: HistoryDateRange {
        draft ?? cycle ?? HistoryDateRange.Preset.thisMonth.range(today: today, calendar: calendar)
    }

    private var startBinding: Binding<Date> {
        Binding { current.start } set: { draft = HistoryDateRange(start: $0, end: max($0, current.end)) }
    }

    private var endBinding: Binding<Date> {
        Binding { current.end } set: { draft = HistoryDateRange(start: current.start, end: $0) }
    }
}
