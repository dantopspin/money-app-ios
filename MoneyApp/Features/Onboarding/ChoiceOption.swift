import Foundation

/// A tile on a one-tap question screen: a symbol and a word, no emoji.
protocol ChoiceOption: Hashable, Identifiable, CaseIterable where AllCases: RandomAccessCollection {
    var title: LocalizedStringResource { get }
    var systemImage: String { get }
}

enum OnboardingGoal: String, ChoiceOption {
    case lastUntilPayday, billsCovered, spendLessSmall, saveForSomething

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .lastUntilPayday: "Make money last until payday"
        case .billsCovered: "Know my bills are covered"
        case .spendLessSmall: "Spend less on small things"
        case .saveForSomething: "Save for something"
        }
    }

    var systemImage: String {
        switch self {
        case .lastUntilPayday: "calendar.badge.clock"
        case .billsCovered: "checkmark.shield"
        case .spendLessSmall: "cup.and.saucer"
        case .saveForSomething: "star"
        }
    }
}

enum OnboardingPain: String, ChoiceOption {
    case forgetBills, smallBuysAddUp, payChanges, notSure

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .forgetBills: "Bills catch me out"
        case .smallBuysAddUp: "Small buys add up"
        case .payChanges: "My pay changes"
        case .notSure: "I'm not sure where it goes"
        }
    }

    var systemImage: String {
        switch self {
        case .forgetBills: "bell.badge"
        case .smallBuysAddUp: "bag"
        case .payChanges: "waveform.path.ecg"
        case .notSure: "questionmark.circle"
        }
    }
}

enum PayRhythm: String, ChoiceOption {
    case monthly, everyTwoWeeks, weekly, changes

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .monthly: "Every month"
        case .everyTwoWeeks: "Every 2 weeks"
        case .weekly: "Every week"
        case .changes: "It changes"
        }
    }

    var systemImage: String {
        switch self {
        case .monthly: "calendar"
        case .everyTwoWeeks: "calendar.day.timeline.left"
        case .weekly: "7.square"
        case .changes: "shuffle"
        }
    }

    /// Default days until the next payday when the person doesn't pick a date.
    var defaultDaysToPayday: Int {
        switch self {
        case .monthly, .changes: 30
        case .everyTwoWeeks: 14
        case .weekly: 7
        }
    }
}

enum BillPreset: String, ChoiceOption {
    case rent, phone, energy, internet, gym, streaming

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .rent: "Rent"
        case .phone: "Phone"
        case .energy: "Energy"
        case .internet: "Internet"
        case .gym: "Gym"
        case .streaming: "Streaming"
        }
    }

    var systemImage: String {
        switch self {
        case .rent: "house"
        case .phone: "iphone"
        case .energy: "bolt"
        case .internet: "wifi"
        case .gym: "figure.run"
        case .streaming: "play.tv"
        }
    }

    /// A starting guess, marked "check this" until the person edits it.
    var guessMinorUnits: Int {
        switch self {
        case .rent: 55_000
        case .phone: 2_400
        case .energy: 9_000
        case .internet: 3_000
        case .gym: 2_600
        case .streaming: 1_099
        }
    }

    /// Spread guessed due dates across the period.
    var dueOffsetDays: Int {
        switch self {
        case .rent: 2
        case .phone: 5
        case .energy: 8
        case .internet: 10
        case .gym: 9
        case .streaming: 12
        }
    }
}
