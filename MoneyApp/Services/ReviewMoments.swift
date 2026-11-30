import Foundation

/// When to ask for an App Store rating (HIG › Ratings and reviews):
/// only after real use, at a natural stopping point, never during onboarding,
/// and rarely. No custom "Do you like the app?" alert first: the system sheet
/// is the whole ask, and iOS itself caps it at three times a year.
@MainActor
enum ReviewMoments {
    private static let daysKey = "reviewActiveDays"
    private static let lastAskedKey = "reviewLastAsked"
    private static let lastVersionKey = "reviewLastVersion"

    /// Distinct days the app was opened, so a burst on day one doesn't count as engagement.
    static func recordActiveDay(_ day: Date, calendar: Calendar = .current) {
        let defaults = UserDefaults.standard
        var days = Set(defaults.stringArray(forKey: daysKey) ?? [])
        days.insert(day.formatted(.iso8601.year().month().day()))
        // Only the count matters; keep the list short.
        defaults.set(Array(days.sorted().suffix(60)), forKey: daysKey)
    }

    /// Asked when a saved payment's Undo window closes: the task is done and
    /// nothing else is on screen. True at most once per version, 120 days apart.
    static func isGoodMoment(paymentCount: Int, now: Date = .now) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "hasFinishedOnboarding") else { return false }
        let activeDays = defaults.stringArray(forKey: daysKey)?.count ?? 0
        guard activeDays >= 5, paymentCount >= 10 else { return false }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard defaults.string(forKey: lastVersionKey) != version else { return false }
        if let last = defaults.object(forKey: lastAskedKey) as? Date,
           now.timeIntervalSince(last) < 120 * 24 * 60 * 60 {
            return false
        }
        return true
    }

    static func markAsked(now: Date = .now) {
        let defaults = UserDefaults.standard
        defaults.set(now, forKey: lastAskedKey)
        defaults.set(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, forKey: lastVersionKey)
    }
}
