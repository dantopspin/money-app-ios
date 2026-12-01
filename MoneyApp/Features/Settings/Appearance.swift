import SwiftUI

/// Settings › Preferences › Appearance: follow the phone, or always light or dark.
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

    var subtitle: LocalizedStringResource {
        switch self {
        case .auto: "Matches your iPhone"
        case .light: "Always light"
        case .dark: "Always dark"
        }
    }

    var systemImage: String {
        switch self {
        case .auto: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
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
