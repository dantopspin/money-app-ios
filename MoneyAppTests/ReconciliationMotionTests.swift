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
}
