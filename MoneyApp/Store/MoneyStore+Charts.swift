import Foundation

extension MoneyStore {
    /// One current presentation model. Category focus and chart style do not
    /// change the underlying figures; actual store inputs still invalidate it.
    func chartsModel(offset: Int, customRange: HistoryDateRange?) -> ChartsModel {
        _ = (payments, plan, bills, archivedCycles, rates, now, calendar)
        if let cached = chartsCache, cached.revision == revision,
           cached.offset == offset, cached.range == customRange {
            return cached.value
        }
        let value = ChartsModel(store: self, offset: offset, customRange: customRange)
        chartsCache = (revision, offset, customRange, value)
        return value
    }
}
