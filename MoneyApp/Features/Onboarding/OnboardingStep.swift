import Foundation

/// Welcome → 5 one-tap questions → building → your plan → reminders → trial.
enum OnboardingStep: Int, CaseIterable, Hashable, Comparable {
    case welcome
    case goal
    case pain
    case payRhythm
    case moneyNow
    case bills
    case building
    case result
    case reminders
    case trial

    static func < (lhs: OnboardingStep, rhs: OnboardingStep) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    static let questionCount = 5

    /// 1...5 for question screens, `nil` elsewhere (no progress bar).
    var questionNumber: Int? {
        switch self {
        case .goal: 1
        case .pain: 2
        case .payRhythm: 3
        case .moneyNow: 4
        case .bills: 5
        default: nil
        }
    }

    var next: OnboardingStep? {
        OnboardingStep(rawValue: rawValue + 1)
    }

    var previous: OnboardingStep? {
        OnboardingStep(rawValue: rawValue - 1)
    }
}
