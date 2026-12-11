import AppIntents
import SwiftUI

/// The one setup step worth a card of its own: a Shortcuts automation that logs
/// every Apple Pay payment as it happens. Steps stay visible; the button opens Shortcuts.
struct CatchApplePayCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image.app("wave.3.right")
                    .font(.title3)
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    .background(Palette.onObsidian.opacity(0.1), in: .rect(cornerRadius: Metrics.tileRadius))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Catch Apple Pay payments")
                        .font(.rowValue)
                    Text("In Shortcuts: Automation → Transaction, then add “Catch an Apple Pay payment” with Amount and Merchant.")
                        .font(.rowDetail)
                        .readingLineHeight(Metrics.readingLineHeight)
                        .opacity(0.8)
                }
            }
            Button {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            } label: {
                Text("Open Shortcuts")
                    .font(.buttonLabel)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                    .foregroundStyle(Palette.onObsidianFill)
                    .background(Palette.onObsidian, in: .capsule)
            }
            .buttonStyle(.pressableAction)
        }
        .padding(18)
        .foregroundStyle(Palette.onObsidian)
        .background(Palette.obsidian, in: .rect(cornerRadius: Metrics.cardRadius))
    }
}


/// A native, scrollable guide; no permissions or automation are created in Koppi.
struct ShortcutsSetupGuide: View {
    @Environment(\.openURL) private var openURL
    @AppStorage(ApplePayReviewMode.storageKey) private var reviewMode: ApplePayReviewMode = .reviewLater
    @AppStorage(ApplePayReviewMode.prototypeGateKey) private var prototypeEnabled = false

    var body: some View {
        ProFeatureGate(feature: .applePayCapture) {
        Form {
            Section {
                Text("Log after Apple Pay")
                    .font(.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Set up a personal automation to send a payment to Koppi's Check list.")
                    .font(.rowDetail)
                Button {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                } label: {
                    Label { Text("Open Shortcuts") } icon: { Image.app("arrow.up.right") }
                        .font(.buttonLabel)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                        .foregroundStyle(Palette.violetText)
                        .background(Palette.lavender, in: .capsule)
                }
                .buttonStyle(.pressableAction)
            }
            if ApplePayReviewMode.isImmediateReviewSupported() && prototypeEnabled {
                Section {
                    Picker("Review mode", selection: $reviewMode) {
                        ForEach(ApplePayReviewMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .frame(minHeight: Metrics.minTapTarget)
                } header: {
                    SettingsHeader("Confirmation")
                } footer: {
                    Text(reviewMode == .reviewImmediately
                         ? "iOS decides when a system prompt can appear. Cancelling does not log an expense. When App Lock or hidden balances are active, payments stay in the Check list instead."
                         : "Captured payments wait silently in Koppi's Check list until you confirm them.")
                }
            }
            Section {
                step("1", "Open Automation in Shortcuts and tap +.")
                step("2", "Choose Transaction and select the cards you want to track.")
                step("3", "Choose Run Immediately if available, then continue.")
            } header: {
                SettingsHeader("Create an automation")
            }
            Section {
                step("4", "Add the Koppi action “Catch an Apple Pay payment”.")
                step("5", "Set Amount and Merchant to the corresponding transaction details. Set Currency if available.")
                step("6", "Save the automation.")
            } header: {
                SettingsHeader("Fill in the action")
            }
            Section {
                Text("After your next supported Apple Pay purchase, open Koppi's Check list and confirm the payment. If nothing appears, review the automation's selected cards and action inputs.")
                    .font(.rowDetail)
            } header: {
                SettingsHeader("Verify it")
            }
            Section {
                ShortcutsLink()
                    .shortcutsLinkStyle(.automatic)
                    .frame(minHeight: Metrics.minTapTarget)
                Text("You can also use Koppi shortcuts with Siri, or assign a shortcut to the Action button or Back Tap in iPhone Settings.")
                    .font(.rowDetail)
            } header: {
                SettingsHeader("Other ways to log")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .softTopEdge()
        .navigationTitle("Shortcuts")
        .toolbarTitleDisplayMode(.inlineLarge)
        }
    }

    private func step(_ number: String, _ instruction: LocalizedStringResource) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.rowValue)
                .foregroundStyle(Palette.violetText)
                .accessibilityHidden(true)
            Text(instruction)
                .font(.medeo(17, relativeTo: .body))
        }
        .frame(minHeight: Metrics.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Step \(number)"))
        .accessibilityValue(Text(instruction))
    }
}
