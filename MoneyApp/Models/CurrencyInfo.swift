import Foundation

/// Per-currency facts that must not depend on the user's locale.
enum CurrencyInfo {
    /// ISO 4217 minor-unit digits. Everything not listed uses 2.
    private static let fractionDigitsByCode: [String: Int] = [
        "JPY": 0, "KRW": 0, "VND": 0, "CLP": 0, "ISK": 0, "UGX": 0, "XAF": 0, "XOF": 0, "PYG": 0,
        "KWD": 3, "BHD": 3, "OMR": 3, "JOD": 3, "TND": 3, "IQD": 3, "LYD": 3,
    ]

    /// Amounts are stored as integers of minor units with each currency's own decimals
    /// (0 JPY, 2 GBP, 3 KWD).
    static func fractionDigits(for code: String) -> Int {
        fractionDigitsByCode[code.uppercased()] ?? 2
    }
}
