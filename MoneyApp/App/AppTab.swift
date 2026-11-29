/// The tabs in the floating Liquid Glass tab bar.
/// `add` is not a real destination: selecting it opens the Add sheet.
enum AppTab: Hashable {
    case today
    case history
    case add
    case plan
    case charts
}
