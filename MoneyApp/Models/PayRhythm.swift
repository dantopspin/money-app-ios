import Foundation

/// How often money arrives. It decides when a pay cycle ends and the next one opens.
enum PayRhythm: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case monthly, everyTwoWeeks, weekly, changes

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .monthly: "Monthly"
        case .everyTwoWeeks: "2 weeks"
        case .weekly: "Weekly"
        case .changes: "Varies"
        }
    }

    var defaultDaysToPayday: Int {
        switch self {
        case .monthly, .changes: 30
        case .everyTwoWeeks: 14
        case .weekly: 7
        }
    }

    /// The payday after `date`. `changes` has no fixed length, so it carries the
    /// length of the cycle that just ended forward.
    func nextPayday(after date: Date, lastCycleDays: Int, calendar: Calendar) -> Date {
        let components: DateComponents = switch self {
        case .weekly: DateComponents(day: 7)
        case .everyTwoWeeks: DateComponents(day: 14)
        case .monthly: DateComponents(month: 1)
        case .changes: DateComponents(day: max(1, lastCycleDays))
        }
        let next = calendar.date(byAdding: components, to: date) ?? date
        // A rhythm must always move forward, or rolling would never finish.
        return next > date ? next : (calendar.date(byAdding: .day, value: 1, to: date) ?? date)
    }

    /// The rhythm a cycle of this many days looks most like. Used to fill in plans
    /// saved before the rhythm was recorded.
    static func inferred(fromDays days: Int) -> PayRhythm {
        switch days {
        case ..<11: .weekly
        case 11..<21: .everyTwoWeeks
        default: .monthly
        }
    }
}
