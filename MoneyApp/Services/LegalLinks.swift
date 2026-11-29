import Foundation

enum LegalLinks {
    /// Apple's standard licence agreement. Replace if you publish your own terms.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") ?? URL.homeDirectory
    /// TODO before App Review: your privacy policy URL (App Store Connect needs it too).
    static let privacy = URL(string: "https://github.com/dantopspin/money-app-ios/blob/main/PRIVACY.md") ?? URL.homeDirectory
}
