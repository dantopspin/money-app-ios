import Foundation
import Testing
@testable import MoneyApp

struct ReviewPromptCoordinatorTests {
    private func withPolicy(_ body: (ReviewPromptCoordinator) -> Void) {
        let name = "review-test-" + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: name) else {
            Issue.record("Could not create isolated defaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: name) }
        body(ReviewPromptCoordinator(defaults: defaults))
    }

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var dates: [Date] {
        let start = calendar.startOfDay(for: now)
        return [start, start, start.addingTimeInterval(-86_400), start.addingTimeInterval(-172_800), start.addingTimeInterval(-172_800)]
    }

    private func eligible(_ policy: ReviewPromptCoordinator, dates: [Date], remaining: Int = 100,
                          trigger: ReviewPromptCoordinator.Trigger = .paymentSaved,
                          version: String = "1.0", now: Date? = nil,
                          onboarding: Bool = true, presenting: Bool = false) -> Bool {
        policy.isEligible(trigger: trigger, paymentDates: dates, remainingToday: remaining,
                          onboardingComplete: onboarding, isPresenting: presenting,
                          version: version, now: now ?? self.now, calendar: calendar)
    }

    @Test func firstPaymentNeverPrompts() {
        withPolicy { policy in
            #expect(!eligible(policy, dates: [now]))
            #expect(!eligible(policy, dates: [now], trigger: .paydayConfirmed))
        }
    }

    @Test func fivePaymentsOnThreeDays() {
        withPolicy { policy in
            #expect(eligible(policy, dates: dates))
            #expect(!eligible(policy, dates: Array(dates.prefix(4))))
            #expect(!eligible(policy, dates: Array(repeating: now, count: 5)))
        }
    }

    @Test func negativeAllowanceAndPresentationBlock() {
        withPolicy { policy in
            #expect(!eligible(policy, dates: dates, remaining: -1))
            #expect(!eligible(policy, dates: dates, onboarding: false))
            #expect(!eligible(policy, dates: dates, presenting: true))
            #expect(eligible(policy, dates: Array(dates.prefix(2)), trigger: .paydayConfirmed))
            #expect(!eligible(policy, dates: dates, remaining: -1, trigger: .paydayConfirmed))
        }
    }

    @Test func respectsVersionAndCooldown() {
        withPolicy { policy in
            policy.markAsked(version: "1.0", now: now)
            #expect(!eligible(policy, dates: dates, version: "1.1", now: now.addingTimeInterval(89 * 86_400)))
            #expect(!eligible(policy, dates: dates, version: "1.0", now: now.addingTimeInterval(91 * 86_400)))
            #expect(eligible(policy, dates: dates, version: "1.1", now: now.addingTimeInterval(90 * 86_400)))
        }
    }
}
