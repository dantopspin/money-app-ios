import SwiftUI
import TipKit

/// Profile (Settings) on the leading side; Say it and the Check list (with its count)
/// on the trailing side. System toolbar items get Liquid Glass and adapt to
/// iPhone Duo's vertical bar.
struct TodayToolbar: ToolbarContent {
    let checkCount: Int
    let openSettings: @MainActor () -> Void
    let openVoice: @MainActor () -> Void
    let openCheckList: @MainActor () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "person.crop.circle", action: openSettings)
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button("Say it", systemImage: "mic", action: openVoice)
                .popoverTip(VoiceTip())
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button("Check list", systemImage: "tray", action: openCheckList)
                .symbolEffect(.bounce, value: checkCount)
                .accessibilityValue(Text("\(checkCount) to check"))
                .popoverTip(CheckListTip())
        }
        .badge(checkCount)
        .visibilityPriority(.high)
    }
}
