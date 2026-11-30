import SwiftUI

/// Settings › Feel › Appearance: follow the phone, or always light or dark.
enum Appearance: String, CaseIterable, Identifiable {
    case auto, light, dark

    static let storageKey = "appearance"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .auto: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// nil follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
