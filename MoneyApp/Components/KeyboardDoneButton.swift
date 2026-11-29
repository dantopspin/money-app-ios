import SwiftUI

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
