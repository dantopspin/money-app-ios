import Foundation

/// A from–to filter for History. Both ends are whole days, inclusive.
struct HistoryDateRange: Equatable, Hashable, Sendable {
    var start: Date
    var end: Date

    func contains(_ date: Date, calendar: Calendar) -> Bool {
        let day = calendar.startOfDay(for: date)
        return day >= calendar.startOfDay(for: min(start, end)) && day <= calendar.startOfDay(for: max(start, end))
    }

    /// "3 Nov – 15 Nov", with the year only when it isn't this year.
    func formatted(calendar: Calendar, now: Date, locale: Locale = .current) -> String {
        let sameYear = calendar.isDate(start, equalTo: now, toGranularity: .year)
            && calendar.isDate(end, equalTo: now, toGranularity: .year)
        var style: Date.FormatStyle = sameYear ? .dateTime.day().month() : .dateTime.day().month().year()
        style.locale = locale
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if calendar.isDate(start, inSameDayAs: end) {
            return start.formatted(style)
        }
        return "\(start.formatted(style)) – \(end.formatted(style))"
    }

    /// Quick picks shown above the two date pickers.
    enum Preset: CaseIterable, Identifiable {
        case last7Days, thisMonth, lastMonth, last3Months

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .last7Days: "Last 7 days"
            case .thisMonth: "This month"
            case .lastMonth: "Last month"
            case .last3Months: "Last 3 months"
            }
        }

        func range(today: Date, calendar: Calendar) -> HistoryDateRange {
            let day = calendar.startOfDay(for: today)
            let monthStart = calendar.dateInterval(of: .month, for: day)?.start ?? day
            switch self {
            case .last7Days:
                return HistoryDateRange(start: calendar.date(byAdding: .day, value: -6, to: day) ?? day, end: day)
            case .thisMonth:
                return HistoryDateRange(start: monthStart, end: day)
            case .lastMonth:
                let start = calendar.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
                let end = calendar.date(byAdding: .day, value: -1, to: monthStart) ?? monthStart
                return HistoryDateRange(start: start, end: end)
            case .last3Months:
                return HistoryDateRange(start: calendar.date(byAdding: .month, value: -3, to: day) ?? day, end: day)
            }
        }
    }
}
