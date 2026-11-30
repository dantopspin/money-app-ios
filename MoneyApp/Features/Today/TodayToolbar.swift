import SwiftUI
import TipKit

/// Profile (Settings) on the leading side; Say it, the Check list (with its count)
/// and the prominent Add on the trailing side. System toolbar items get Liquid Glass and adapt to
/// iPhone Duo's vertical bar.
struct TodayToolbar: ToolbarContent {
    let checkCount: Int
    let openSettings: @MainActor () -> Void
    let openVoice: @MainActor () -> Void
    let openCheckList: @MainActor () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "person.crop.circle", action: openSettings)
                // Voice Control: say what the icon looks like, not only its name.
                .accessibilityInputLabels([Text("Settings"), Text("Profile"), Text("Account")])
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: openVoice) { Label { Text("Say it") } icon: { Image.app("mic") } }
                .accessibilityInputLabels([Text("Say it"), Text("Voice"), Text("Microphone")])
                .popoverTip(VoiceTip())
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button("Check list", systemImage: "tray", action: openCheckList)
                .symbolEffect(.bounce, value: checkCount)
                .accessibilityValue(Text("\(checkCount) to check"))
                .accessibilityInputLabels([Text("Check list"), Text("Inbox"), Text("Tray")])
                .tourStop(.checkList)
                // The badge goes on the item's content, not on the ToolbarItem.
                .badge(checkCount)
        }
        .visibilityPriority(.high)

        // The screen's one primary action: tinted, last, never pushed into overflow.
        ToolbarItem(placement: .topBarPinnedTrailing) {
            AddPaymentToolbarButton(sourceID: "add.today")
                .tourStop(.addPayment)
        }
    }
}
