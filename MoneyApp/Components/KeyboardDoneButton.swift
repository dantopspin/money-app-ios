import SwiftUI
import UIKit

enum CurrencyKeyboard {
    /// Zero-decimal currencies use `.numberPad`; fractional currencies (2- and 3-decimal)
    /// use `.decimalPad`. Signed balance/reconciliation fields retain `.numbersAndPunctuation`.
    static func type(for currencyCode: String, allowsNegative: Bool = false) -> UIKeyboardType {
        if allowsNegative { return .numbersAndPunctuation }
        return CurrencyInfo.fractionDigits(for: currencyCode) == 0 ? .numberPad : .decimalPad
    }
}

extension View {
    /// Decimal and number pads have no return key, so without this the keyboard
    /// can't be put away. Adds Done above the keyboard; `dismiss` clears focus.
    func keyboardDoneButton(_ dismiss: @escaping @MainActor () -> Void) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done", action: dismiss)
                    .fontWeight(.semibold)
            }
        }
    }
}
