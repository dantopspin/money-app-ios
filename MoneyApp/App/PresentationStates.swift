import Foundation

enum BottomAccessory: Equatable {
    case none, undo(UndoableChange), notice(StatusNotice)

    static func resolve(menuOpen: Bool, undo: UndoableChange?, notice: StatusNotice?) -> Self {
        guard !menuOpen else { return .none }
        if let undo { return .undo(undo) }
        if let notice { return .notice(notice) }
        return .none
    }
}

/// Entrance and menu can overlap during the first frame (including screenshots).
enum AddBarPresentation: Equatable {
    case enteringClosed, enteringOpen, settledClosed, settledOpen

    var isOpen: Bool { self == .enteringOpen || self == .settledOpen }
    var isSettled: Bool { self == .settledOpen || self == .settledClosed }

    mutating func setOpen(_ open: Bool) {
        self = isSettled ? (open ? .settledOpen : .settledClosed) : (open ? .enteringOpen : .enteringClosed)
    }

    mutating func settle() {
        self = isOpen ? .settledOpen : .settledClosed
    }
}

enum PaydayPromptState: Equatable {
    case idle, failed
    mutating func record(success: Bool) { self = success ? .idle : .failed }
}

enum TodayReviewState: Equatable {
    case idle, scheduled(paymentID: UUID, token: UUID), blocked

    mutating func finish(token: UUID) {
        guard case .scheduled(_, let current) = self, current == token else { return }
        self = .idle
    }
}

enum TourEligibility: Equatable {
    case blocked, eligible, presenting
    static func resolve(seen: Bool, presenting: Bool, screenClear: Bool, hasStops: Bool) -> Self {
        if presenting { return .presenting }
        return !seen && screenClear && hasStops ? .eligible : .blocked
    }
}
