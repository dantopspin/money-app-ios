import Foundation

struct ChartsCacheKey: Equatable {
    let paymentsRevision: Int
    let planRevision: Int
    let billsRevision: Int
    let archivedCyclesRevision: Int
    let ratesRevision: Int
    let clockRevision: Int
    let offset: Int
    let range: HistoryDateRange?
}

extension MoneyStore {
    /// One current presentation model. Category focus and chart style do not
    /// change the underlying figures; actual store inputs still invalidate it.
    func chartsModel(offset: Int, customRange: HistoryDateRange?) -> ChartsModel {
        _ = (payments, plan, bills, archivedCycles, rates, now, calendar)
        let key = ChartsCacheKey(
            paymentsRevision: paymentsRevision,
            planRevision: planRevision,
            billsRevision: billsRevision,
            archivedCyclesRevision: archivedCyclesRevision,
            ratesRevision: ratesRevision,
            clockRevision: clockRevision,
            offset: offset,
            range: customRange
        )
        if let cached = chartsCache, cached.key == key {
            return cached.value
        }
        let value = ChartsModel(store: self, offset: offset, customRange: customRange)
        chartsCache = (key, value)
        return value
    }
}
