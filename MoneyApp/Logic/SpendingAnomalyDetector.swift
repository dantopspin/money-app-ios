import Foundation

/// Deterministic, on-device spending anomaly and pace detector.
/// - Reuses `EverydayInsights.frozenValue` so transfers and unresolved currency valuations are excluded.
/// - Enforces minimum historical sample thresholds to avoid noisy or misleading alerts.
/// - Deduplicates overlapping alerts per category (e.g. suppresses drift if a spike is already reported).
enum SpendingAnomalyDetector {
    enum Kind: String, Equatable, Sendable {
        case unsustainablePace
        case unusualExpense
        case categorySpike
        case categoryDrift
    }

    enum Severity: Int, Comparable, Equatable, Sendable {
        case info = 0
        case caution = 1
        case warning = 2

        static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    struct Insight: Identifiable, Equatable, Sendable {
        let id: String
        let kind: Kind
        let severity: Severity
        let systemImage: String
        let category: SpendCategory?
        let paymentID: Payment.ID?
        let primaryAmount: Int?
        let baselineAmount: Int?
        let percentChange: Int?
        let projectedShortfallDays: Int?
    }

    // Minimum sample thresholds
    static let minHistoryForUnusualExpense = 5
    static let minHistoryDaysForSpike = 60
    static let minCategoryCountForSpike = 3
    static let minHistoryDaysForDrift = 90
    static let minElapsedDaysForPace = 3
    static let minRemainingDaysForPace = 2

    static func detect(
        payments: [Payment],
        bills: [Bill],
        plan: SpendingPlan,
        allowance: DailyAllowance,
        now: Date,
        calendar: Calendar
    ) -> [Insight] {
        let currency = plan.currencyCode
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now

        // Filter to valued non-transfer outgoing expenses only.
        struct ValuedExpense {
            let payment: Payment
            let units: Int
        }
        let expenses: [ValuedExpense] = payments.compactMap { payment in
            guard payment.kind == .moneyOut,
                  let units = EverydayInsights.frozenValue(payment, currency: currency),
                  units > 0 else { return nil }
            return ValuedExpense(payment: payment, units: units)
        }
        guard !expenses.isEmpty else { return [] }

        let earliestDate = expenses.map(\.payment.date).min() ?? now
        var insights: [Insight] = []

        // 1. Unsustainable spending pace before payday
        if let paceInsight = detectUnsustainablePace(
            expenses: expenses.map { ($0.payment, $0.units) },
            plan: plan,
            allowance: allowance,
            today: today,
            tomorrow: tomorrow,
            calendar: calendar
        ) {
            insights.append(paceInsight)
        }

        // 2–4: Single O(N) pass to bucket 90-day non-bill expenses by category and
        // accumulate 30/60/90-day window totals for spike and drift detection.
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: tomorrow) ?? today
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: tomorrow) ?? today
        let sixtyDaysAgo = calendar.date(byAdding: .day, value: -60, to: tomorrow) ?? today
        let ninetyDaysAgo = calendar.date(byAdding: .day, value: -90, to: tomorrow) ?? today
        let minMinorFloor = minorUnitFloor(for: currency)

        struct WindowBucket {
            var sum: Int = 0
            var count: Int = 0
        }

        var recentExpenses: [ValuedExpense] = []
        var nonBill90ByCategory: [SpendCategory: [ValuedExpense]] = [:]
        var window3: [SpendCategory: WindowBucket] = [:] // last 30 days
        var window2: [SpendCategory: WindowBucket] = [:] // 30–60 days ago
        var window1: [SpendCategory: WindowBucket] = [:] // 60–90 days ago

        for item in expenses where item.payment.billID == nil {
            let date = item.payment.date
            guard date >= ninetyDaysAgo && date < tomorrow else { continue }
            let category = item.payment.category
            nonBill90ByCategory[category, default: []].append(item)
            if date >= sevenDaysAgo {
                recentExpenses.append(item)
            }
            if date >= thirtyDaysAgo {
                var bucket = window3[category] ?? WindowBucket()
                bucket.sum = bucket.sum.addingClamped(item.units)
                bucket.count += 1
                window3[category] = bucket
            } else if date >= sixtyDaysAgo {
                var bucket = window2[category] ?? WindowBucket()
                bucket.sum = bucket.sum.addingClamped(item.units)
                bucket.count += 1
                window2[category] = bucket
            } else {
                var bucket = window1[category] ?? WindowBucket()
                bucket.sum = bucket.sum.addingClamped(item.units)
                bucket.count += 1
                window1[category] = bucket
            }
        }

        // 2. Unusual individual expense (recent 7 days vs 90-day category median)
        recentExpenses.sort { $0.units > $1.units }
        var flaggedUnusualCategories = Set<SpendCategory>()
        for candidate in recentExpenses {
            let category = candidate.payment.category
            guard !flaggedUnusualCategories.contains(category),
                  let categoryHistory = nonBill90ByCategory[category] else { continue }
            let baselineUnits = categoryHistory
                .filter { $0.payment.id != candidate.payment.id && $0.payment.date < candidate.payment.date }
                .map(\.units)
                .sorted()

            guard baselineUnits.count >= minHistoryForUnusualExpense else { continue }
            let median = baselineUnits[baselineUnits.count / 2]
            guard median > 0 else { continue }
            // Must be >= 2.2x median AND at least minMinorFloor above median to avoid noisy micro-spend alerts.
            let threshold = Int((Double(median) * 2.2).rounded())
            if candidate.units >= threshold && (candidate.units - median) >= minMinorFloor {
                let pct = Int((Double(candidate.units - median) / Double(median) * 100).rounded())
                insights.append(Insight(
                    id: "unusual-\(candidate.payment.id.uuidString)",
                    kind: .unusualExpense,
                    severity: .caution,
                    systemImage: "exclamationmark.triangle",
                    category: category,
                    paymentID: candidate.payment.id,
                    primaryAmount: candidate.units,
                    baselineAmount: median,
                    percentChange: pct,
                    projectedShortfallDays: nil
                ))
                flaggedUnusualCategories.insert(category)
                if flaggedUnusualCategories.count >= 2 { break }
            }
        }

        // 3. Category spending spike (last 30 days vs previous 30 days)
        var spikedCategories = Set<SpendCategory>()

        if earliestDate <= sixtyDaysAgo {
            var spikeCandidates: [(SpendCategory, Int, Int, Int)] = []
            for (category, curBucket) in window3 {
                guard let prevBucket = window2[category], prevBucket.count >= minCategoryCountForSpike else { continue }
                let curSum = curBucket.sum
                let prevSum = prevBucket.sum
                guard prevSum > 0 else { continue }
                if curSum >= Int((Double(prevSum) * 1.5).rounded()) && (curSum - prevSum) >= minMinorFloor {
                    let pct = Int((Double(curSum - prevSum) / Double(prevSum) * 100).rounded())
                    spikeCandidates.append((category, curSum, prevSum, pct))
                }
            }
            for (category, curSum, prevSum, pct) in spikeCandidates.sorted(by: { ($0.1 - $0.2) > ($1.1 - $1.2) }).prefix(2) {
                spikedCategories.insert(category)
                insights.append(Insight(
                    id: "spike-\(category.rawValue)",
                    kind: .categorySpike,
                    severity: .caution,
                    systemImage: "arrow.up.right",
                    category: category,
                    paymentID: nil,
                    primaryAmount: curSum,
                    baselineAmount: prevSum,
                    percentChange: pct,
                    projectedShortfallDays: nil
                ))
            }
        }

        // 4. Category drift (3 consecutive 30-day windows rising monotonically >= 25%)
        if earliestDate <= ninetyDaysAgo {
            for (category, b3) in window3 where !spikedCategories.contains(category) {
                guard let b2 = window2[category], let b1 = window1[category],
                      b1.count > 0, b2.count > 0 else { continue }
                let s3 = b3.sum
                let s2 = b2.sum
                let s1 = b1.sum
                guard s1 > 0, s3 > s2, s2 > s1,
                      s3 >= Int((Double(s1) * 1.25).rounded()),
                      (s3 - s1) >= minMinorFloor else { continue }
                let pct = Int((Double(s3 - s1) / Double(s1) * 100).rounded())
                insights.append(Insight(
                    id: "drift-\(category.rawValue)",
                    kind: .categoryDrift,
                    severity: .info,
                    systemImage: "chart.line.uptrend.xyaxis",
                    category: category,
                    paymentID: nil,
                    primaryAmount: s3,
                    baselineAmount: s1,
                    percentChange: pct,
                    projectedShortfallDays: nil
                ))
                break // At most one drift insight to avoid noise
            }
        }

        return insights.sorted { $0.severity > $1.severity }
    }

    private static func detectUnsustainablePace(
        expenses: [(Payment, Int)],
        plan: SpendingPlan,
        allowance: DailyAllowance,
        today: Date,
        tomorrow: Date,
        calendar: Calendar
    ) -> Insight? {
        let cycleStart = calendar.startOfDay(for: plan.start)
        let elapsedDays = max(0, calendar.dateComponents([.day], from: cycleStart, to: today).day ?? 0) + 1
        let daysLeft = allowance.daysLeft
        guard elapsedDays >= minElapsedDaysForPace, daysLeft >= minRemainingDaysForPace else { return nil }
        guard !allowance.isEstimate else { return nil }

        let everydaySpentInCycle = expenses
            .filter { $0.0.billID == nil && $0.0.date >= cycleStart && $0.0.date < tomorrow }
            .reduce(0) { $0.addingClamped($1.1) }
        guard everydaySpentInCycle > 0 else { return nil }

        let avgDailyPace = everydaySpentInCycle / elapsedDays
        let sustainableDaily = max(0, allowance.dailyAmount)
        guard sustainableDaily > 0 else {
            return Insight(
                id: "pace-exhausted",
                kind: .unsustainablePace,
                severity: .warning,
                systemImage: "gauge.with.needle",
                category: nil,
                paymentID: nil,
                primaryAmount: avgDailyPace,
                baselineAmount: 0,
                percentChange: nil,
                projectedShortfallDays: daysLeft
            )
        }

        // Flag if average daily pace exceeds sustainable daily allowance by >= 20%.
        guard avgDailyPace >= Int((Double(sustainableDaily) * 1.20).rounded()) else { return nil }
        let remainingPool = max(0, allowance.remainingToday) + max(0, sustainableDaily) * max(0, daysLeft - 1)
        let daysAffordable = avgDailyPace > 0 ? remainingPool / avgDailyPace : daysLeft
        let shortfallDays = max(1, daysLeft - daysAffordable)
        let pctOver = Int((Double(avgDailyPace - sustainableDaily) / Double(sustainableDaily) * 100).rounded())

        return Insight(
            id: "pace-warning",
            kind: .unsustainablePace,
            severity: .warning,
            systemImage: "gauge.with.needle",
            category: nil,
            paymentID: nil,
            primaryAmount: avgDailyPace,
            baselineAmount: sustainableDaily,
            percentChange: pctOver,
            projectedShortfallDays: shortfallDays
        )
    }

    /// Meaningful minimum delta (10 major units) so micro-fluctuations never trigger alerts.
    private static func minorUnitFloor(for currencyCode: String) -> Int {
        let digits = CurrencyInfo.fractionDigits(for: currencyCode)
        var scale = 1
        for _ in 0..<digits { scale *= 10 }
        return 10 * scale
    }
}
