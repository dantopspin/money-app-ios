/// The tabs in the floating Liquid Glass tab bar.
/// `add` is not a real destination: selecting it opens the Add sheet.
enum AppTab: Hashable {
    case today
    case history
    case plan
    case charts
    /// The + circle at the trailing end. Selecting it opens the Add menu.
    case add
}
