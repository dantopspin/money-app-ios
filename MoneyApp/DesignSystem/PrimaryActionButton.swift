import SwiftUI

/// The one main button per screen: full width, 56 pt, near-black Liquid Glass.
struct PrimaryActionButton: View {
    let title: LocalizedStringResource
    let action: @MainActor () -> Void

    init(_ title: LocalizedStringResource, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.buttonLabel)
                .frame(maxWidth: .infinity, minHeight: Metrics.primaryButtonHeight - 20)
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.ink)
        .foregroundStyle(Palette.inkInverse)
        .controlSize(.large)
    }
}

#Preview {
    PrimaryActionButton("Save payment") { }
        .padding()
}
