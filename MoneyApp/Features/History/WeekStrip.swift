import SwiftUI

/// A week of days above History: swipe for earlier weeks, tap a day to jump
/// to it. A dot marks days with spending. Future days can't be picked.
///
/// Pages a week at a time and opens on this week. Weeks go back to the first
/// payment (a year at most), so there's no endless scrolling into empty months.
/// Adapted from Balaji Venkatesh's horizontal calendar.
struct WeekStrip: View {
    /// Spending per day (start of day → minor units). Days missing had none.
    let spentByDay: [Date: Money]
    let earliest: Date
    let today: Date
    var calendar: Calendar = .current
    let selection: Date?
    let onSelect: @MainActor (Date) -> Void

    @Environment(\.locale) private var locale
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var visibleWeek: Date?

    var body: some View {
        let weeks = weekStarts

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(headerDate.formatted(.dateTime.month(.wide).year().locale(locale)))
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                    .animation(reduceMotion ? nil : .appSnappy, value: visibleWeek)
                Spacer()
            }
            .padding(.horizontal)

            if dynamicTypeSize.isAccessibilitySize {
                DatePicker("Date", selection: Binding(
                    get: { selection ?? today },
                    set: { onSelect(calendar.startOfDay(for: $0)) }
                ), in: min(calendar.startOfDay(for: earliest), today)...today, displayedComponents: .date)
                .datePickerStyle(.compact)
                .padding(.horizontal)
                .frame(minHeight: Metrics.minTapTarget)
            } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(weeks, id: \.self) { start in
                        HStack(spacing: 0) {
                            ForEach(days(from: start), id: \.self) { day in
                                dayButton(day)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.horizontal, 8)
                        .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $visibleWeek)
            .defaultScrollAnchor(.trailing)
            // A horizontal scroll view takes all the height it's offered; a week is one row.
            .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 8)
    }

    /// Uses the midpoint of the visible week so month-boundary weeks don't flip backward.
    private var headerDate: Date {
        guard let visibleWeek else { return today }
        return calendar.date(byAdding: .day, value: 3, to: visibleWeek) ?? visibleWeek
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = selection.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let isFuture = day > today
        let spent = spentByDay[day]

        return Button {
            onSelect(day)
        } label: {
            VStack(spacing: 6) {
                Text(day, format: .dateTime.weekday(.abbreviated))
                    .font(.caption)
                    .foregroundStyle(Palette.iron)

                Text(day, format: .dateTime.day())
                    .font(.rowValue)
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Palette.inkInverse : (isToday ? Palette.violetText : Palette.ink))
                    .frame(width: Metrics.minTapTarget - 6, height: Metrics.minTapTarget - 6)
                    .background {
                        if isSelected {
                            Circle()
                                .fill(Palette.ink)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                        }
                    }

                Circle()
                    .fill(Palette.violet)
                    .frame(width: 5, height: 5)
                    .opacity(spent == nil ? 0 : 1)
            }
            .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer { Text(day, format: .dateTime.weekday(.wide).day().month()) }
        .disabled(isFuture)
        .opacity(isFuture ? 0.35 : 1)
        .animation(reduceMotion ? nil : .appSnappy, value: isSelected)
        .accessibilityLabel(accessibilityLabel(for: day, spent: spent, isToday: isToday))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibilityLabel(for day: Date, spent: Money?, isToday: Bool) -> Text {
        let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
        let name = isToday ? AppLanguage.localized("Today, \(date)", locale: locale) : date
        if maskBalances { return Text(name) }
        if let spent {
            return Text("\(name), \(spent.formatted(locale: locale)) spent")
        }
        return Text("\(name), no spending")
    }

    // MARK: Weeks

    private var weekStarts: [Date] {
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start else { return [] }
        let yearAgo = calendar.date(byAdding: .weekOfYear, value: -52, to: thisWeek) ?? thisWeek
        let first = calendar.dateInterval(of: .weekOfYear, for: max(earliest, yearAgo))?.start ?? thisWeek
        var weeks: [Date] = []
        var week = first
        while week <= thisWeek {
            weeks.append(week)
            guard let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week) else { break }
            week = next
        }
        return weeks
    }

    private func days(from start: Date) -> [Date] {
        (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
}
