import SwiftUI
import TipKit

struct CheckListTip: Tip {
    var title: Text { Text("Payments we caught") }
    var message: Text? { Text("Apple Pay and bank alerts wait here. One tap to confirm.") }
    var image: Image? { Image(systemName: "tray") }
}
