import Foundation
import Testing
@testable import MoneyApp

/// Plan's − / + under the split bar: held, it repeats; each step stays in bounds.
@MainActor
struct SetAsideStepperTests {
    @Test("One step, within 0 and the most that can be put aside")
    func steps() {
        #expect(PlanSetAsideStepper.stepped(1_000, by: 500, max: 10_000) == 1_500)
        #expect(PlanSetAsideStepper.stepped(1_000, by: -500, max: 10_000) == 500)
        #expect(PlanSetAsideStepper.stepped(9_800, by: 500, max: 10_000) == 10_000)
        #expect(PlanSetAsideStepper.stepped(200, by: -500, max: 10_000) == 0)
    }

    @Test("Held to the end, it stops exactly at the bound", arguments: [(0, 500, 10_000), (10_000, -500, 10_000), (0, 300, 1_000)])
    func heldToBound(start: Int, delta: Int, upper: Int) {
        var value = start
        var steps = 0
        while true {
            let next = PlanSetAsideStepper.stepped(value, by: delta, max: upper)
            if next == value { break }
            value = next
            steps += 1
        }
        #expect(value == (delta > 0 ? upper : 0))
        #expect(steps == (upper + abs(delta) - 1) / abs(delta))
    }

    /// Found in the simulator: a 3 s hold fired the action ten times but moved one
    /// step, because each repeat added the step to the amount the view last drew.
    @Test("Repeats before a redraw each add a step, and stop at the bound")
    func repeatsBuildOnTheSavedAmount() {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        let plan = SpendingPlan(limit: Money(minorUnits: 10_000, currencyCode: "GBP"), start: start, end: end)
        let store = MoneyStore(snapshot: MoneySnapshot(cards: [], payments: [], bills: [], plan: plan, checkItems: []), now: now, calendar: calendar)

        for _ in 0..<10 { store.stepSetAside(by: 2_000) }
        #expect(store.plan.setAside == store.maxSetAside)

        for _ in 0..<3 { store.stepSetAside(by: -2_000) }
        #expect(store.plan.setAside == store.maxSetAside - 6_000)

        for _ in 0..<10 { store.stepSetAside(by: -2_000) }
        #expect(store.plan.setAside == nil)
    }

    @Test("Huge amounts and bounds don't overflow")
    func overflow() {
        #expect(PlanSetAsideStepper.stepped(Int.max - 1, by: 500, max: Int.max) == Int.max)
        #expect(PlanSetAsideStepper.stepped(Int.min, by: -500, max: 10_000) == 0)
        #expect(PlanSetAsideStepper.stepped(5_000, by: 500, max: -1) == 0)
    }
}

/// docs/MOTION.md: bars grow 30 ms apart, in at most seven groups, left to right.
@MainActor
struct DailyBarsRiseTests {
    @Test("The spec's numbers")
    func spec() {
        #expect(DailyBars.maxGroups == 7)
        #expect(DailyBars.stagger == .milliseconds(30))
    }

    @Test("At most seven groups, in order, none empty", arguments: [1, 3, 7, 8, 14, 28, 31])
    func groups(count: Int) {
        let groups = (0..<count).map { DailyBars.group(of: $0, count: count) }
        #expect(groups == groups.sorted())
        #expect(groups.first == 0)
        #expect(Set(groups).count == min(7, count))
        #expect(groups.allSatisfy { (0..<7).contains($0) })
    }

    @Test("No days, no groups")
    func empty() {
        #expect(DailyBars.group(of: 0, count: 0) == 0)
    }

    /// Runs `rise`, recording each group shown; `cancelAt` throws from that pause.
    func run(from risen: Int?, reduceMotion: Bool = false, cancelAt: Int? = nil) async -> (shown: [Int], finished: Bool, pauses: Int) {
        var shown: [Int] = []
        var finished = false
        var pauses = 0
        await DailyBars.rise(from: risen, reduceMotion: reduceMotion) {
            pauses += 1
            if pauses == cancelAt { throw CancellationError() }
        } show: { shown.append($0) } finish: { finished = true }
        return (shown, finished, pauses)
    }

    @Test("First appear: seven groups in order, 30 ms apart (six pauses)")
    func firstAppear() async {
        let result = await run(from: nil)
        #expect(result.shown == [1, 2, 3, 4, 5, 6, 7])
        #expect(result.pauses == 6)
        #expect(!result.finished)
    }

    @Test("Leaving mid-rise stops it there; reopening carries on, never starts over")
    func leaveAndReturn() async {
        let left = await run(from: nil, cancelAt: 3)
        #expect(left.shown == [1, 2, 3])
        let back = await run(from: left.shown.last)
        #expect(back.shown == [4, 5, 6, 7])
        let again = await run(from: 7)
        #expect(again.shown.isEmpty && again.pauses == 0)
    }

    @Test("Reduce Motion, from the start or switched on mid-rise: all grown at once")
    func reduceMotion() async {
        for risen in [nil, 3] as [Int?] {
            let result = await run(from: risen, reduceMotion: true)
            #expect(result.finished)
            #expect(result.shown.isEmpty && result.pauses == 0)
        }
        // Shown grown while it's on, whatever the rise had reached.
        #expect((0..<31).allSatisfy { DailyBars.isRisen(index: $0, count: 31, risenGroups: 2, reduceMotion: true) })
        #expect((0..<31).allSatisfy { DailyBars.isRisen(index: $0, count: 31, risenGroups: nil, reduceMotion: true) })
    }

    @Test("A period change mid-rise: the new days rise by their own groups, left to right", arguments: [3, 7, 14, 31])
    func periodChange(newCount: Int) {
        // Three of seven groups have risen when the period changes.
        let risen = (0..<newCount).map { DailyBars.isRisen(index: $0, count: newCount, risenGroups: 3, reduceMotion: false) }
        // Risen bars come first, then the rest: no gaps.
        #expect(risen == risen.sorted { $0 && !$1 })
        #expect(risen.contains(true))
        // When the rise reaches seven, every day of any period is up.
        #expect((0..<newCount).allSatisfy { DailyBars.isRisen(index: $0, count: newCount, risenGroups: 7, reduceMotion: false) })
        // Before it starts, none is.
        #expect(!(0..<newCount).contains { DailyBars.isRisen(index: $0, count: newCount, risenGroups: nil, reduceMotion: false) })
    }
}
