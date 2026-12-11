import Foundation

/// Controls how Apple Pay transactions delivered by Shortcuts are handled.
/// Default is `.reviewLater` (silent Check list capture). Immediate system
/// confirmation remains gated off in production builds until verified on
/// physical hardware with a real Wallet Transaction automation.
enum ApplePayReviewMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case reviewLater
    case reviewImmediately

    static let storageKey = "applePay.reviewMode"
    static let prototypeGateKey = "applePay.prototype.immediateReview"

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .reviewLater: "Review later"
        case .reviewImmediately: "Review immediately"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .reviewLater:
            "Saves captured payments silently to Koppi's Check list so you can confirm them later."
        case .reviewImmediately:
            "Asks iOS to show a confirmation prompt right after a supported Wallet automation. Cancelling does not log an expense."
        }
    }

    /// Production builds keep immediate confirmation gated off until real Wallet
    /// Transaction automation behavior is verified on hardware. In Debug builds,
    /// set `UserDefaults.standard.set(true, forKey: ApplePayReviewMode.prototypeGateKey)`
    /// or pass `-applePay.prototype.immediateReview YES` to enable the prototype.
    static func isImmediateReviewSupported(defaults: UserDefaults = .standard) -> Bool {
        #if DEBUG
        return defaults.bool(forKey: prototypeGateKey)
        #else
        return false
        #endif
    }

    static func stored(defaults: UserDefaults = .standard) -> ApplePayReviewMode {
        guard let raw = defaults.string(forKey: storageKey),
              let mode = ApplePayReviewMode(rawValue: raw) else {
            return .reviewLater
        }
        return mode
    }

    /// Resolves the active review mode while enforcing the production gate and
    /// privacy rules (App Lock and balance masking always fall back to silent review later).
    static func effectiveMode(
        defaults: UserDefaults = .standard,
        isAppLocked: Bool,
        isBalanceMasked: Bool,
        prototypeSupported: Bool? = nil
    ) -> ApplePayReviewMode {
        let supported = prototypeSupported ?? isImmediateReviewSupported(defaults: defaults)
        guard supported, !isAppLocked, !isBalanceMasked else { return .reviewLater }
        return stored(defaults: defaults)
    }
}
