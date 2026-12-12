import Foundation

/// What the widget shows, written by the app every time money data changes.
/// Holds today's number and tomorrow's, so the widget can roll over at midnight
/// without opening the app.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// The widget's `kind`, shared so the app reloads only this timeline.
    static let widgetKind = "SpendToday"
    static let goalsWidgetKind = "SavingsGoals"
    static let subscriptionsWidgetKind = "UpcomingSubscriptions"
    static let quickAddWidgetKind = "QuickAddWidget"

    struct GoalSummary: Codable, Equatable, Sendable, Identifiable {
        let id: UUID
        var name: String
        var savedMinorUnits: Int
        var targetMinorUnits: Int
        var currencyCode: String
        var fractionDigits: Int
        var targetDate: Date?

        var progress: Double {
            guard targetMinorUnits > 0 else { return 0 }
            return min(1, max(0, Double(savedMinorUnits) / Double(targetMinorUnits)))
        }
    }

    struct SubscriptionRenewal: Codable, Equatable, Sendable, Identifiable {
        let id: UUID
        var name: String
        var amountMinorUnits: Int
        var currencyCode: String
        var fractionDigits: Int
        var dueDate: Date
    }

    struct QuickAddPreset: Codable, Equatable, Sendable, Identifiable {
        let id: UUID
        var title: String
        var amountMinorUnits: Int
        var currencyCode: String
        var fractionDigits: Int
        var categoryRaw: String
    }

    /// Start of the day these numbers are for.
    var day: Date
    var currencyCode: String
    var fractionDigits: Int
    /// A: today's daily number.
    var dailyAmount: Int
    /// What the ring shows now. Negative means over.
    var remainingToday: Int
    /// Tomorrow's daily number if nothing else is spent today. `nil` on the last day.
    var tomorrowAmount: Int?
    /// Remaining spendable pool at the start of tomorrow (`L - K - S_through_today - B_unpaid`),
    /// so Day 3+ midnight rollovers recompute `pool ÷ daysLeft` without opening the app.
    /// Optional for backwards compatibility with older serialized widget snapshots.
    var tomorrowRemainingPool: Int? = nil
    var daysUntilPayday: Int
    var nextBillName: String?
    var nextBillAmount: Int?
    var nextBillDue: Date?
    /// The payday this cycle ends on. Past it these numbers mean nothing until the
    /// app opens and rolls the cycle, so the widget says so instead of showing a
    /// figure that has stopped moving. `nil` in files written before cycles rolled.
    var cycleEnd: Date?
    /// Optional for older widget snapshots.
    var isEstimate: Bool? = nil
    /// Optional so widgets can still decode older app-group snapshots.
    var hasPlan: Bool? = nil
    /// Optional summaries for savings goals, upcoming subscriptions, and quick-add widgets.
    var goals: [GoalSummary]? = nil
    var upcomingSubscriptions: [SubscriptionRenewal]? = nil
    var quickAddPresets: [QuickAddPreset]? = nil
    var isBiometricLockEnabled: Bool? = nil
    var ledgerID: UUID? = nil

    static let fileName = "widget.json"

    static var fileURL: URL {
        SharedContainer.url.appending(path: fileName)
    }

    static func load() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() throws {
        try JSONEncoder().encode(self).write(to: WidgetSnapshot.fileURL, options: .atomic)
    }

    var isOver: Bool { remainingToday < 0 }

    /// Payday has passed and the app has not opened since, so nothing here is true.
    func isExpired(at date: Date, calendar: Calendar) -> Bool {
        guard let cycleEnd else {
            let elapsed = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: date)).day ?? 0
            return elapsed >= daysUntilPayday
        }
        return calendar.startOfDay(for: date) >= calendar.startOfDay(for: cycleEnd)
    }

    var ringProgress: Double {
        guard dailyAmount > 0 else { return 0 }
        return min(1, max(0, Double(remainingToday) / Double(dailyAmount)))
    }

    /// The snapshot as it will look at the start of `date` (for midnight entries).
    func rolledOver(to date: Date, calendar: Calendar) -> WidgetSnapshot {
        let target = calendar.startOfDay(for: date)
        let original = calendar.startOfDay(for: day)
        guard target > original else { return self }
        var next = self
        next.day = target
        let elapsed = max(0, calendar.dateComponents([.day], from: original, to: target).day ?? 0)
        if let cycleEnd {
            next.daysUntilPayday = max(0, calendar.dateComponents([.day], from: target, to: calendar.startOfDay(for: cycleEnd)).day ?? 0)
        } else {
            next.daysUntilPayday = max(0, daysUntilPayday - min(elapsed, max(0, daysUntilPayday)))
        }
        let amount: Int
        if let pool = tomorrowRemainingPool, next.daysUntilPayday > 0 {
            amount = Self.divideRounded(pool, by: next.daysUntilPayday)
        } else {
            amount = tomorrowAmount ?? dailyAmount
        }
        next.dailyAmount = amount
        next.remainingToday = amount
        next.tomorrowAmount = nil
        if let due = nextBillDue, calendar.startOfDay(for: due) < target {
            next.nextBillDue = nil
            next.nextBillName = nil
            next.nextBillAmount = nil
        }
        return next
    }

    /// Integer division rounded half away from zero (mirrors `AllowanceCalculator.divideRounded`).
    private static func divideRounded(_ numerator: Int, by denominator: Int) -> Int {
        precondition(denominator > 0, "Divide by a positive number of days")
        let quotient = numerator / denominator
        let remainder = numerator % denominator
        guard abs(remainder) >= denominator / 2 + denominator % 2 else { return quotient }
        return quotient + (numerator < 0 ? -1 : 1)
    }

    /// Shared by both provider entry points, so preview and timeline use identical dates.
    static func presentation(_ saved: WidgetSnapshot?, at date: Date, calendar: Calendar) -> (snapshot: WidgetSnapshot?, isCycleOver: Bool) {
        guard let saved, saved.hasPlan != false else { return (nil, false) }
        return (saved.rolledOver(to: date, calendar: calendar), saved.isExpired(at: date, calendar: calendar))
    }

    func format(_ minorUnits: Int, showsFraction: Bool = true, locale: Locale = .current) -> String {
        Self.format(minorUnits, currencyCode: currencyCode, fractionDigits: fractionDigits, showsFraction: showsFraction, locale: locale)
    }

    static func format(_ minorUnits: Int, currencyCode: String, fractionDigits: Int, showsFraction: Bool = true, locale: Locale = .current) -> String {
        var scale = Decimal(1)
        for _ in 0..<fractionDigits { scale *= 10 }
        let value = Decimal(minorUnits) / scale
        let style = Decimal.FormatStyle.Currency(code: currencyCode, locale: locale)
            .precision(.fractionLength(showsFraction ? fractionDigits : 0))
        return value.formatted(style).replacing("\u{FFE5}", with: "\u{00A5}")
    }

    static let placeholder = WidgetSnapshot(
        day: .now,
        currencyCode: "GBP",
        fractionDigits: 2,
        dailyAmount: 5_385,
        remainingToday: 4_185,
        tomorrowAmount: 5_385,
        daysUntilPayday: 13,
        nextBillName: "Rent",
        nextBillAmount: 55_000,
        nextBillDue: Calendar.current.date(byAdding: .day, value: 2, to: .now),
        cycleEnd: Calendar.current.date(byAdding: .day, value: 13, to: .now)
    )
}
