import WidgetKit

struct SpendTodayEntry: TimelineEntry {
    let date: Date
    /// `nil` until the app has been opened once (or the App Group isn't set up).
    let snapshot: WidgetSnapshot?
}

/// Two entries: now, and midnight with tomorrow's number. The app reloads the
/// timeline every time a payment changes.
struct SpendTodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> SpendTodayEntry {
        SpendTodayEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (SpendTodayEntry) -> Void) {
        let snapshot = context.isPreview ? (WidgetSnapshot.load() ?? .placeholder) : WidgetSnapshot.load()
        completion(SpendTodayEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SpendTodayEntry>) -> Void) {
        let calendar = Calendar.current
        let now = Date.now
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let saved = WidgetSnapshot.load()
        // A snapshot from an earlier day is stale: show the rolled-over number.
        let current = saved?.rolledOver(to: now, calendar: calendar)
        var entries = [SpendTodayEntry(date: now, snapshot: current)]
        if let current {
            entries.append(SpendTodayEntry(date: midnight, snapshot: current.rolledOver(to: midnight, calendar: calendar)))
        }
        let refresh = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}
