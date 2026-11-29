import SwiftUI
import TipKit

/// First-week guidance with TipKit: small, dismissible tips on the real screen,
/// shown once each, instead of a blocking tutorial.
struct DailyNumberTip: Tip {
    var title: Text { Text("This is today's money") }
    var message: Text? { Text("Rent and other bills are already taken out. Spend under this and you'll make it to payday.") }
    var image: Image? { Image(systemName: "circle.dashed") }
}
