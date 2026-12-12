import Foundation
import Testing
@testable import MoneyApp

/// The app's state machines are small enough to check every state, or every
/// sequence of moves up to a length. For these, a passing test is a proof over
/// that space, not a sample. Rules that turned out false are in the README's
/// "Invariants" section with their counterexample.
@MainActor
struct InvariantTests {
    // MARK: Onboarding steps

    /// next and previous are inverses, the chain visits every step once, and the
    /// progress dots count up 0...3 across exactly the four setup steps, in order.
    @Test func onboardingStepsFormOneLine() {
        var visited: [OnboardingStep] = []
        var step: OnboardingStep? = .welcome
        while let current = step {
            visited.append(current)
            if let next = current.next { #expect(next.previous == current) }
            if let previous = current.previous { #expect(previous.next == current) }
            step = current.next
        }
        #expect(visited == OnboardingStep.allCases)
        #expect(visited.compactMap(\.setupIndex) == Array(0..<OnboardingStep.setupCount))
        #expect(OnboardingStep.welcome.previous == nil)
        #expect(OnboardingStep.trial.next == nil)
    }

    // MARK: Window sheet

    /// Every sequence of up to five presents: exactly one sheet, the last one asked
    /// for, and Add's source only while Add is up. Settings is a page pushed on Today,
    /// so it closes any sheet instead. 7^5 = 16,807 sequences.
    @Test func routerAlwaysShowsTheLastSheetAskedFor() {
        enum Move: CaseIterable { case add, addFromToday, voice, snap, checkList, settings, none }
        func expected(_ move: Move) -> AppSheet? {
            switch move {
            case .add: .add(source: nil)
            case .addFromToday: .add(source: "add.today")
            case .voice: .voice
            case .snap: .snap
            case .checkList: .checkList
            case .settings: nil
            case .none: nil
            }
        }

        var sequences: [[Move]] = [[]]
        for _ in 0..<5 {
            sequences = sequences.flatMap { sequence in Move.allCases.map { sequence + [$0] } }
        }
        for sequence in sequences {
            let router = AppRouter()
            var last: AppSheet?
            for move in sequence {
                switch move {
                case .add: router.presentAdd()
                case .addFromToday: router.presentAdd(from: "add.today")
                case .voice: router.presentVoice()
                case .snap: router.presentSnap()
                case .checkList: router.presentCheckList()
                case .settings: router.presentSettings()
                case .none: router.sheet = nil
                }
                last = expected(move)
            }
            #expect(router.sheet == last, "\(sequence)")
            if sequence.last == .settings {
                #expect(router.todayDestination == .settings && router.selectedTab == .today, "\(sequence)")
            }
            if case .add(let source) = router.sheet {
                #expect(router.addSourceID == source)
            } else {
                #expect(router.addSourceID == nil)
            }
        }
    }

    /// Opens count returns from the background only: for every sequence of up to
    /// eight scene changes, opens = 1 + the backgrounds that were followed by an active.
    @Test func opensCountOnlyReturnsFromTheBackground() {
        var sequences: [[Bool]] = [[]]
        for _ in 0..<8 {
            sequences = sequences.flatMap { [$0 + [true], $0 + [false]] }
        }
        for sequence in sequences {
            let router = AppRouter()
            var expected = 1
            var wasBackground = false
            for becameActive in sequence {
                if becameActive {
                    router.sceneDidBecomeActive()
                    if wasBackground { expected += 1 }
                    wasBackground = false
                } else {
                    router.sceneDidEnterBackground()
                    wasBackground = true
                }
            }
            #expect(router.opens == expected, "\(sequence)")
        }
    }

    @Test func openingRollSkipsBriefReturns() {
        let router = AppRouter()
        let start = ContinuousClock.now
        #expect(router.shouldRollOnOpen)
        router.sceneDidBecomeActive(at: start)
        #expect(router.opens == 1)
        router.sceneDidEnterBackground(at: start)
        router.sceneDidBecomeActive(at: start + .milliseconds(9999))
        #expect(!router.shouldRollOnOpen)
        #expect(router.opens == 2)
        router.sceneDidEnterBackground(at: start + .seconds(12))
        router.sceneDidEnterBackground(at: start + .seconds(21))
        router.sceneDidBecomeActive(at: start + .seconds(22))
        #expect(router.shouldRollOnOpen)
        #expect(router.opens == 3)
    }

    // MARK: Money

    /// Days left is at least 1 and counts today, for every day of a whole year
    /// against every payday in the next 62 days.
    @Test func daysLeftIsNeverZero() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        guard let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)) else { return }
        for offset in 0..<366 {
            guard let today = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            for ahead in 0...62 {
                guard let end = calendar.date(byAdding: .day, value: ahead, to: today) else { continue }
                let days = AllowanceCalculator.daysLeft(from: today, to: end, calendar: calendar)
                #expect(days == max(1, ahead), "\(today) → \(end)")
            }
        }
    }

    /// Put-aside money is clamped to what's free when it's set.
    @Test func setAsideIsClampedWhenSet() {
        let fixture = MoneyFixture()
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [], payments: [], bills: [], plan: fixture.plan(), checkItems: []), now: fixture.now, calendar: fixture.calendar)
        store.setAside(10_000_000)
        #expect(store.plan.setAside == store.maxSetAside)
        store.setAside(-5)
        #expect(store.plan.setAside == nil)
    }

    /// Counterexample, kept on purpose: put-aside money is checked only when set.
    /// Spend more afterwards and K can be more than what's left, so the daily
    /// number goes negative while money is "put aside". The rule stays as the
    /// spec says (you spent past your plan); this pins the behaviour so a change
    /// to it is deliberate.
    @Test func setAsideIsNotReclampedAfterSpending() {
        let fixture = MoneyFixture()
        let card = UUID()
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [], payments: [], bills: [], plan: fixture.plan(), checkItems: []), now: fixture.now, calendar: fixture.calendar)
        store.setAside(store.maxSetAside)
        store.payments.append(Payment(amount: Money(minorUnits: 50_000, currencyCode: "GBP"), category: .groceries, cardID: card, date: fixture.day(-1)))
        #expect((store.plan.setAside ?? 0) > store.maxSetAside)
        #expect(store.allowance.dailyAmount < 0)
    }
}
