import Foundation

enum LegalLinks {
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") ?? URL.homeDirectory
    // Configure the verified public host and numeric App Store ID before submission.
    static let productionDomain = "money.example"
    static let privacy = URL(string: "https://\(productionDomain)/privacy") ?? URL.homeDirectory

    static var writeReview: URL? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "AppStoreID") as? String,
              !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return URL(string: "https://apps.apple.com/app/id\(id)?action=write-review")
    }
}
