import SwiftUI

extension EnvironmentValues {
    /// The window's namespace for zoom transitions, set once in `RootView`, so a sheet
    /// presented at the window (Add, Check list) grows out of the button deep in a tab
    /// that asked for it, and shrinks back into it when dismissed or swiped down.
    /// Optional with no default instance (`@Entry` guidance); views fall back to a local one.
    @Entry var zoomNamespace: Namespace.ID?
}

/// The ids that pair a `matchedTransitionSource` with its `.navigationTransition(.zoom)`.
/// Every sheet or push that comes from a visible control zooms from that control, the way
/// Wallet's Orders sheet grows out of its toolbar button. When the source isn't on screen
/// (a widget link, a notification) the system falls back to the standard presentation.
enum ZoomSource {
    /// The violet + in the tab bar: Type it, Say it and Snap it all grow out of it.
    static let add = "zoom.add"
    static let checkList = "zoom.checkList"
    static let charts = "zoom.charts"
    /// Today's front card: the purchase preview grows out of the number it's about.
    static let spendingPreview = "zoom.spendingPreview"
    /// The Weekly recap button on Today.
    static let recap = "zoom.recap"
    /// Plan’s payday pill, paired with EditPlanSheet in the window namespace.
    static let payday = "zoom.payday"

    /// A card in Today's stack, or the stack's + Card button for a new one.
    /// Takes `CardEditorTarget.id`: the card's UUID string, or "new".
    static func card(_ editorID: String) -> String { "zoom.card.\(editorID)" }
}
