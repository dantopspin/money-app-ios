import SwiftUI

/// Profile (Settings) on the leading side; Charts and the Check list (with its count)
/// on the trailing side. Add (Type, Say, Snap) is the + in the tab bar. System toolbar items get Liquid Glass and adapt to
/// iPhone Duo's vertical bar.
struct TodayToolbar: ToolbarContent {
    /// Charts and the Check list each grow out of their button (`ZoomSource`). Settings uses a native push.
    let zoom: Namespace.ID
    let checkCount: Int
    var isMasked = false
    var toggleMask: @MainActor () -> Void = {}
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
            Button(action: toggleMask) {
                Label {
                    Text(isMasked ? "Show Today's amounts" : "Hide Today's amounts")
                } icon: {
                    Image.app(isMasked ? "eye.slash" : "eye")
                }
                .labelStyle(.iconOnly)
            }
            .accessibilityLabel(isMasked ? Text("Show Today's amounts") : Text("Hide Today's amounts"))
            .accessibilityHint(Text("Only amounts on Today are affected."))
            .accessibilityValue(isMasked ? Text("Hidden") : Text("Visible"))
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: openCharts) { Label { Text("Charts") } icon: { Image.app("chart.bar") } }
                .accessibilityInputLabels([Text("Charts"), Text("Spending"), Text("Graphs")])
        }
        .koppiMatchedTransitionSource(id: ZoomSource.charts, in: zoom)

        if #available(iOS 27.0, *) {
            ToolbarItem(placement: .topBarTrailing) {
                checkListButton
            }
            .visibilityPriority(.high)
            .matchedTransitionSource(id: ZoomSource.checkList, in: zoom)
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                checkListButton
            }
            .koppiMatchedTransitionSource(id: ZoomSource.checkList, in: zoom)
        }
    }

    private var checkListButton: some View {
        Button("Check list", systemImage: "tray", action: openCheckList)
            .symbolEffect(.bounce, value: checkCount)
            .accessibilityValue(Text("\(checkCount) to check"))
            .accessibilityInputLabels([Text("Check list"), Text("Inbox"), Text("Tray")])
            // The badge goes on the item's content, not on the ToolbarItem.
            .badge(checkCount)
    }
}
