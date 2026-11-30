import SwiftUI

/// Profile (Settings) on the leading side; Charts and the Check list (with its count)
/// on the trailing side. Add (Type, Say, Snap) is the + in the tab bar. System toolbar items get Liquid Glass and adapt to
/// iPhone Duo's vertical bar.
struct TodayToolbar: ToolbarContent {
    let checkCount: Int
    let openSettings: @MainActor () -> Void
    let openCharts: @MainActor () -> Void
    let openCheckList: @MainActor () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
        }

        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "person.crop.circle", action: openSettings)
                // Voice Control: say what the icon looks like, not only its name.
                .accessibilityInputLabels([Text("Settings"), Text("Profile"), Text("Account")])
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: openCharts) { Label { Text("Charts") } icon: { Image.app("chart.bar") } }
                .accessibilityInputLabels([Text("Charts"), Text("Spending"), Text("Graphs")])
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
    }
}
