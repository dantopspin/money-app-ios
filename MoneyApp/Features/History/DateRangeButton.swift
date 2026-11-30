import SwiftUI

/// The calendar button in History's toolbar. Opens a small popover (a popover
/// on iPhone too, zooming out of the button) with quick picks and a from–to.
/// Changes apply as you make them; Clear puts History back to everything.
/// Technique from Balaji Venkatesh's CustomMenu sample.
struct DateRangeButton: View {
    @Binding var range: HistoryDateRange?
    let today: Date

    @Environment(\.calendar) private var calendar
    @State private var isPresented = false
    @Namespace private var namespace

    var body: some View {
        Button(range == nil ? "Dates" : "Dates, filtered", systemImage: range == nil ? "calendar" : "calendar.badge.checkmark") {
            isPresented = true
        }
        .matchedTransitionSource(id: "dates", in: namespace)
        .accessibilityValue(range.map { Text($0.formatted(calendar: calendar, now: today)) } ?? Text("All dates"))
        .popover(isPresented: $isPresented) {
            DateRangeForm(range: $range, today: today)
                .presentationCompactAdaptation(.popover)
                .navigationTransition(.zoom(sourceID: "dates", in: namespace))
        }
        .haptic(.selection, trigger: isPresented)
    }
}

private struct DateRangeForm: View {
    @Binding var range: HistoryDateRange?
    let today: Date
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Show payments from")
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)

            // Quick picks: one tap, then done.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { presets }
                VStack(alignment: .leading, spacing: 8) { presets }
            }

            Divider()

            DatePicker("From", selection: startBinding, in: ...today, displayedComponents: .date)
            DatePicker("To", selection: endBinding, in: startBinding.wrappedValue...today, displayedComponents: .date)

            if range != nil {
                Button("Show all dates", systemImage: "xmark.circle", role: .destructive) {
                    withAnimation(.appSnappy) { range = nil }
                    dismiss()
                }
                .font(.rowDetail)
            }
        }
        .font(.rowDetail)
        .padding()
        .frame(minWidth: 300)
    }

    @ViewBuilder
    private var presets: some View {
        ForEach(HistoryDateRange.Preset.allCases) { preset in
            let value = preset.range(today: today, calendar: calendar)
            Button(String(localized: preset.title)) {
                withAnimation(.appSnappy) { range = value }
                dismiss()
            }
            .buttonStyle(.bordered)
            .tint(range == value ? Palette.violetText : Palette.iron)
            .controlSize(.small)
        }
    }

    private var current: HistoryDateRange {
        range ?? HistoryDateRange.Preset.thisMonth.range(today: today, calendar: calendar)
    }

    private var startBinding: Binding<Date> {
        Binding { current.start } set: { range = HistoryDateRange(start: $0, end: max($0, current.end)) }
    }

    private var endBinding: Binding<Date> {
        Binding { current.end } set: { range = HistoryDateRange(start: current.start, end: $0) }
    }
}
