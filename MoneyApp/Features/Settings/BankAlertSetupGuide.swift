import SwiftUI

struct BankAlertSetupGuide: View {
    var body: some View {
        List {
            Section {
                Text("Koppi cannot read notifications from other apps. You can choose to pass bank messages through a personal Shortcuts automation.")
                Text("Only supported outgoing payments are captured. Raw message text is not saved by Koppi.")
            } header: {
                Text("Bank alerts")
            }
            Section {
                Text("1. Open Shortcuts, then Automation, and create a personal automation.")
                Text("2. Choose Message for SMS or Email for email.")
                Text("3. Select your bank's sender. Do not use an unrestricted sender filter.")
                Text("4. Choose Run Immediately if available, then create a blank automation.")
                Text("5. Add Koppi's Catch a bank alert action. Set Message text to the incoming message or email body if Shortcuts provides it.")
                Text("6. Test with a supported message, then open Koppi and review the Check list.")
            } header: {
                Text("Setup guide")
            }
            Section {
                Text("Example: Purchase USD 12.50")
                    .font(.rowTitle)
                Text("Use a single explicit currency code and amount. Messages with balances, additional numbers, refunds or verification codes are rejected.")
                Text("If your automation cannot provide the message body, use manual entry or bank statement import instead.")
                Text("To stop capture, disable or delete the automation in Shortcuts.")
            } header: {
                Text("Troubleshooting")
            }
        }
        .font(.rowDetail)
        .koppiScrollSurface(.detailList)
        .navigationTitle("Bank alerts")
        .nativeInteractivePop()
    }
}
