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
        await notifications.isAllowed()
    }

    /// Where bill and morning reminders go. Tests put their own here.
    static var notifications: any ReminderCenter = SystemReminderCenter()

    /// Bill and morning reminders carry amounts; the trial one is about the
    /// subscription, which deleting your records doesn't end.
    static func isFinancial(_ identifier: String) -> Bool {
        identifier.hasPrefix(billPrefix) || identifier == morningID
    }

    private static let rescheduling = LatestOnly()

    /// Safe to call on every change: one rebuild runs at a time, and calls during it
    /// become one more, so an older one can't finish last and leave stale reminders.
    static func reschedule(for store: MoneyStore) async {
        await rescheduling.run { isCurrent in
            await rebuild(for: store, isCurrent: isCurrent)
        }
    }

    private static func rebuild(for store: MoneyStore, isCurrent: () -> Bool) async {
        let stale = await notifications.pendingIdentifiers().filter(isFinancial)
        notifications.removePending(stale)
        // No card means no plan yet: a first run, or onboarding again after "Delete
        // all data". There's no number or bill to remind anyone about, and none shown
        // may still carry old amounts: this runs after any rebuild that was already
        // going, so it also catches one that fired while that rebuild finished.
        guard hasPlan(store) else {
            notifications.removeDelivered(await notifications.deliveredIdentifiers().filter(isFinancial))
            return
        }
        guard await notifications.isAllowed() else { return }

        for request in buildRequests(for: store) {
            // A newer rebuild is waiting and starts by clearing these.
            guard isCurrent() else { return }
            try? await notifications.add(request)
        }
    }

    /// After everything was deleted. Reminders already on the Lock Screen still show
    /// the old amounts, so they go; so does anything pending. Then one more rebuild:
    /// it waits behind any rebuild that began before the delete (and may still add a
    /// reminder from it), then reads the empty store, leaves nothing pending and
    /// clears what was delivered meanwhile.
    static func forgetFinancialReminders(for store: MoneyStore) async {
        notifications.removeDelivered(await notifications.deliveredIdentifiers().filter(isFinancial))
        notifications.removePending(await notifications.pendingIdentifiers().filter(isFinancial))
        await reschedule(for: store)
    }

    static func hasPlan(_ store: MoneyStore) -> Bool {
        !store.cards.isEmpty
    }

    /// Everything that should be pending for what the store holds now.
    static func buildRequests(for store: MoneyStore, defaults: UserDefaults = .standard) -> [UNNotificationRequest] {
        var requests: [UNNotificationRequest] = []
        if defaults.object(forKey: billsKey) as? Bool ?? true {
            requests += billRequests(for: store)
        }
        if defaults.object(forKey: morningKey) as? Bool ?? true, let morning = morningRequest(for: store) {
            requests.append(morning)
        }
        return requests
    }

    /// "Rent is due tomorrow. £550 is already counted in your daily number."
    static func billRequests(for store: MoneyStore) -> [UNNotificationRequest] {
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
            let amount = bill.amount.formatted()
            content.body = String(localized: "\(amount) is due tomorrow.")
            content.sound = .default
            content.threadIdentifier = "bills"
            content.interruptionLevel = .active
            content.relevanceScore = 0.8
            content.targetContentIdentifier = "today"
            return request(id: billPrefix + bill.id.uuidString, content: content, at: fireDate, calendar: store.calendar)
        }
    }

    /// "Good morning. You can spend £53 today." Quiet: no sound, doesn't light the screen.
    static func morningRequest(for store: MoneyStore) -> UNNotificationRequest? {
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
        guard let request = trialEndingRequest(on: expiration, productName: productName) else { return }
        try? await center.add(request)
    }

    /// Two days before by the calendar, so a clock change doesn't move the hour.
    static func trialEndingRequest(on expiration: Date, productName: String, now: Date = .now, calendar: Calendar = .current) -> UNNotificationRequest? {
        guard let fireDate = calendar.date(byAdding: .day, value: -2, to: expiration), fireDate > now else { return nil }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your free trial ends in 2 days")
        content.body = String(localized: "Your first payment for \(productName) is on \(expiration.formatted(date: .abbreviated, time: .omitted)). Cancel any time in Settings.")
        content.sound = .default
        content.interruptionLevel = .active
        content.targetContentIdentifier = "settings"
        return request(id: trialID, content: content, at: fireDate, calendar: calendar)
    }

    private static func request(id: String, content: UNNotificationContent, at date: Date, calendar: Calendar) -> UNNotificationRequest {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }
}

/// Runs one piece of work at a time. Calls while it runs don't queue up: the newest
/// replaces the rest and runs once, after it.
@MainActor
final class LatestOnly {
    typealias Work = @MainActor (_ isCurrent: () -> Bool) async -> Void

    private var generation = 0
    private var latest: Work?
    private var isRunning = false

    /// Returns at once when work is already running; that run will do this too.
    func run(_ work: @escaping Work) async {
        generation += 1
        latest = work
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        while let next = latest {
            latest = nil
            let current = generation
            await next { self.generation == current }
        }
    }
}

/// The parts of the notification center the bill and morning reminders use.
@MainActor
protocol ReminderCenter: AnyObject {
    func isAllowed() async -> Bool
    func pendingIdentifiers() async -> [String]
    func deliveredIdentifiers() async -> [String]
    func removePending(_ identifiers: [String])
    func removeDelivered(_ identifiers: [String])
    func add(_ request: UNNotificationRequest) async throws
}

@MainActor
final class SystemReminderCenter: ReminderCenter {
    private var center: UNUserNotificationCenter { .current() }

    func isAllowed() async -> Bool {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func deliveredIdentifiers() async -> [String] {
        await center.deliveredNotifications().map(\.request.identifier)
    }

    func removePending(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func removeDelivered(_ identifiers: [String]) {
        guard !identifiers.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }
}
