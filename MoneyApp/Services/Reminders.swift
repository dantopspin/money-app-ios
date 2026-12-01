import Foundation
@preconcurrency import UserNotifications

/// The local reminders onboarding promises: the evening before a bill is due,
/// the morning number, and two days before a free trial ends.
///
/// Bills and the morning number are rebuilt from scratch whenever the data
/// changes or the app opens, so they never go stale. Only the next morning is
/// scheduled: its number is only true if nothing else changes, and a week of
/// stale mornings would be worse than none.
@MainActor
enum Reminders {
    /// Settings toggles. Both on by default once permission is granted.
    static let billsKey = "remindBills"
    static let morningKey = "remindMorning"

    private static let billPrefix = "bill."
    private static let morningID = "morning"
    private static let trialID = "trial"
    private static let morningHour = 8
    private static let billEveningHour = 18
    /// iOS keeps at most 64 pending requests per app.
    private static let maxBills = 20

    private static var center: UNUserNotificationCenter { .current() }

    /// `providesAppNotificationSettings` adds a "Money Notification Settings"
    /// link in the system's Settings that opens our own Reminders section.
    static func requestPermission() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .badge, .sound, .providesAppNotificationSettings])) ?? false
        return granted
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    static func isAllowed() async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    static func clearFinancialNotifications() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    static func reschedule(for store: MoneyStore) async {
        guard !store.isWriteBlocked, !store.cards.isEmpty, await isAllowed(), !store.cards.isEmpty else { return }
        let pending = await center.pendingNotificationRequests()
        let stale = pending.map(\.identifier).filter { $0.hasPrefix(billPrefix) || $0 == morningID }
        center.removePendingNotificationRequests(withIdentifiers: stale)

        let defaults = UserDefaults.standard
        var requests: [UNNotificationRequest] = []
        if defaults.object(forKey: billsKey) as? Bool ?? true {
            requests += billRequests(for: store)
        }
        if defaults.object(forKey: morningKey) as? Bool ?? true, let morning = morningRequest(for: store) {
            requests.append(morning)
        }
        for request in requests {
            try? await center.add(request)
        }
    }

    /// "Rent is due tomorrow. £550 is already counted in your daily number."
    private static func billRequests(for store: MoneyStore) -> [UNNotificationRequest] {
        let unpaid = store.bills
            .filter { !$0.isPaid && $0.dueDate >= store.startOfToday }
            .sorted { $0.dueDate < $1.dueDate }
        return unpaid.prefix(maxBills).compactMap { bill in
            guard let dayBefore = store.calendar.date(byAdding: .day, value: -1, to: store.calendar.startOfDay(for: bill.dueDate)),
                  let fireDate = store.calendar.date(bySettingHour: billEveningHour, minute: 0, second: 0, of: dayBefore),
                  fireDate > store.now
            else { return nil }

            let content = UNMutableNotificationContent()
            content.title = String(localized: "\(bill.name) is due tomorrow")
            let amount = (store.toPlanCurrency(bill.amount) ?? bill.amount).formatted()
            content.body = String(localized: "\(amount) is already counted in your daily number.")
            content.sound = .default
            content.threadIdentifier = "bills"
            content.interruptionLevel = .active
            content.relevanceScore = 0.8
            content.targetContentIdentifier = "today"
            return request(id: billPrefix + bill.id.uuidString, content: content, at: fireDate, calendar: store.calendar)
        }
    }

    /// "Good morning. You can spend £53 today." Quiet: no sound, doesn't light the screen.
    private static func morningRequest(for store: MoneyStore) -> UNNotificationRequest? {
        let calendar = store.calendar
        guard let todayAtEight = calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: store.now) else { return nil }

        let fireDate: Date
        let amount: Int
        if todayAtEight > store.now {
            fireDate = todayAtEight
            amount = store.allowance.dailyAmount
        } else {
            guard let tomorrowAtEight = calendar.date(byAdding: .day, value: 1, to: todayAtEight),
                  let tomorrow = store.widgetSnapshot.tomorrowAmount
            else { return nil }
            fireDate = tomorrowAtEight
            amount = tomorrow
        }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Good morning")
        let formatted = Money(minorUnits: amount, currencyCode: store.currencyCode).formatted()
        content.body = amount > 0
            ? String(localized: "You can spend \(formatted) today.")
            : String(localized: "Nothing left to spend today. Tomorrow's number is in the app.")
        content.threadIdentifier = "daily"
        content.interruptionLevel = .passive
        content.relevanceScore = 0.3
        content.targetContentIdentifier = "today"
        return request(id: morningID, content: content, at: fireDate, calendar: calendar)
    }

    /// The trial timeline promises this. Set when a trial starts, cleared once it's no longer a trial.
    static func scheduleTrialEnding(on expiration: Date?, productName: String) async {
        center.removePendingNotificationRequests(withIdentifiers: [trialID])
        guard let expiration, await isAllowed() else { return }
        let fireDate = expiration.addingTimeInterval(-2 * 24 * 60 * 60)
        guard fireDate > .now else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your free trial ends in 2 days")
        content.body = String(localized: "Your first payment for \(productName) is on \(expiration.formatted(date: .abbreviated, time: .omitted)). Cancel any time in Settings.")
        content.sound = .default
        content.interruptionLevel = .active
        content.targetContentIdentifier = "settings"
        try? await center.add(request(id: trialID, content: content, at: fireDate, calendar: .current))
    }

    private static func request(id: String, content: UNNotificationContent, at date: Date, calendar: Calendar) -> UNNotificationRequest {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }
}
