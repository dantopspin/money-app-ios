import WidgetKit

struct SpendTodayEntry: TimelineEntry {
    let date: Date
    /// `nil` until the app has been opened once (or the App Group isn't set up).
    let snapshot: WidgetSnapshot?
    /// Payday has passed and the app hasn't opened since, so the saved numbers are
    /// for a cycle that is over. Better to ask than to show a number that stopped
    /// moving days ago.
    var isCycleOver = false
    /// Precomputed outside SwiftUI body so `QuickAddWidgetView` never performs disk I/O during layout.
    var pendingQuickAddCount = 0
}

/// Two entries: now, and midnight with tomorrow's number. The app reloads the
/// timeline every time a payment changes.
struct SpendTodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpendTodayEntry {
        SpendTodayEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SpendTodayEntry) -> Void) {
        let snapshot = context.isPreview ? (WidgetSnapshot.load() ?? .placeholder) : WidgetSnapshot.load()
        let now = Date.now
        let calendar = Calendar.current
        let presentation = WidgetSnapshot.presentation(snapshot, at: now, calendar: calendar)
        let pendingCount = context.isPreview ? 0 : PendingWidgetQuickAdd.loadQueue().count
        completion(SpendTodayEntry(date: now, snapshot: presentation.snapshot, isCycleOver: presentation.isCycleOver, pendingQuickAddCount: pendingCount))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SpendTodayEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date.now
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let saved = WidgetSnapshot.load()
        let pendingCount = PendingWidgetQuickAdd.loadQueue().count
        // A snapshot from an earlier day is stale: show the rolled-over number.
        let current = WidgetSnapshot.presentation(saved, at: now, calendar: calendar)
        var entries = [SpendTodayEntry(date: now, snapshot: current.snapshot, isCycleOver: current.isCycleOver, pendingQuickAddCount: pendingCount)]
        if saved != nil {
            let next = WidgetSnapshot.presentation(saved, at: midnight, calendar: calendar)
            entries.append(SpendTodayEntry(date: midnight, snapshot: next.snapshot, isCycleOver: next.isCycleOver, pendingQuickAddCount: pendingCount))
        }
        let refresh = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}
