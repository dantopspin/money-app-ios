import SwiftUI

/// The last tile in the Today stack: a dashed outline that opens the card editor.
struct NewCardTile: View {
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.title2)
                Text("New card")
                    .font(.rowDetail)
            }
            .foregroundStyle(Palette.iron)
            .frame(maxWidth: .infinity, minHeight: 140)
            .background {
                RoundedRectangle(cornerRadius: Metrics.cardRadius)
                    .strokeBorder(Palette.ash, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            }
            .contentShape(.rect(cornerRadius: Metrics.cardRadius))
        }
        .buttonStyle(.pressable)
    }
}
