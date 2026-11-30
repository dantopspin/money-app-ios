import Foundation

/// A short message in the tab bar's bottom accessory when something the person
/// asked for didn't work, with a way to try again. Only for requests they made
/// (pull to refresh); background retries stay quiet, so being offline doesn't nag.
enum StatusNotice: Equatable, Sendable {
    case ratesFailed
    case syncFailed

    var message: LocalizedStringResource {
        switch self {
        case .ratesFailed: "Couldn't update exchange rates"
        case .syncFailed: "Couldn't sync the shared plan"
        }
    }

    var systemImage: String {
        switch self {
        case .ratesFailed: "arrow.triangle.2.circlepath"
        case .syncFailed: "person.2.slash"
        }
    }
}
