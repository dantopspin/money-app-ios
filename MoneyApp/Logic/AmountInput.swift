import Foundation

/// Keypad entry for an amount, kept as typed text so "12." and "12.50" survive
/// until saving. Converts to minor units without floating point.
struct AmountInput: Equatable, Sendable {
    enum Key: Hashable, Sendable {
        case digit(Int)
        case decimal
        case delete
    }

    private(set) var text: String
    let fractionDigits: Int
    /// Guard against absurd input (and layout bombs). 12 whole digits is plenty.
    static let maxWholeDigits = 12

    init(fractionDigits: Int, text: String = "") {
        self.fractionDigits = fractionDigits
        self.text = text
    }

    init(money: Money) {
        self.fractionDigits = money.fractionDigits
        let value = money.magnitude.decimalValue
        var plain = "\(value)"
        if plain.contains(".") {
            while plain.hasSuffix("0") { plain.removeLast() }
            if plain.hasSuffix(".") { plain.removeLast() }
        }
        self.text = money.minorUnits == 0 ? "" : plain
    }

    var isEmpty: Bool { minorUnits == 0 }

    /// Returns `false` when the key was ignored (so the caller can play an error haptic).
    @discardableResult
    mutating func press(_ key: Key) -> Bool {
        switch key {
        case .delete:
            guard !text.isEmpty else { return false }
            text.removeLast()
            return true
        case .decimal:
            guard fractionDigits > 0, !text.contains(".") else { return false }
            text = text.isEmpty ? "0." : text + "."
            return true
        case .digit(let digit):
            guard (0...9).contains(digit) else { return false }
            if let dot = text.firstIndex(of: ".") {
                guard text[text.index(after: dot)...].count < fractionDigits else { return false }
            } else {
                guard text.count < AmountInput.maxWholeDigits else { return false }
                if text == "0" {
                    text = "\(digit)"
                    return true
                }
            }
            text += "\(digit)"
            return true
        }
    }

    /// Integer minor units, e.g. "12.5" with 2 digits → 1250.
    var minorUnits: Int {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let whole = Int(parts.first.map(String.init) ?? "") ?? 0
        var fraction = parts.count > 1 ? String(parts[1]) : ""
        while fraction.count < fractionDigits { fraction += "0" }
        var scale = 1
        for _ in 0..<fractionDigits { scale *= 10 }
        return whole * scale + (Int(fraction) ?? 0)
    }
}
