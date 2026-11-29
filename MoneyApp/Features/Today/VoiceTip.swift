import SwiftUI
import TipKit

/// Shown after the first saved payment, so it doesn't compete with the other tips.
struct VoiceTip: Tip {
    static let paymentSaved = Tips.Event(id: "paymentSaved")

    var title: Text { Text("Say a few at once") }
    var message: Text? { Text("\"Coffee 4.50, taxi 12\" adds both. Or ask Siri to log a payment.") }
    var image: Image? { Image(systemName: "mic") }

    var rules: [Rule] {
        [
            #Rule(Self.paymentSaved) { $0.donations.count >= 1 },
        ]
    }
}
