import StoreKit
import SwiftUI
import UIKit
@preconcurrency import UserNotifications

/// The bottom bar: one main button per screen, plus a quiet secondary link where needed.
struct OnboardingFooter: View {
    let model: OnboardingModel
    let finish: @MainActor () -> Void
    @Environment(PurchaseManager.self) private var purchases
    @Environment(MoneyStore.self) private var store
    @Environment(\.purchase) private var purchase
    @State private var purchaseFailed = false
    /// Re-running onboarding, or a "Don't Allow" from before, changes what the button can do.
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 4) {
            switch model.step {
            case .building:
                EmptyView()
            case .result where model.billsExceedMoney:
                EmptyView()
            default:
                PrimaryActionButton(primaryTitle, action: primaryAction)
                    .disabled(!model.canContinue || model.isPurchasing || (model.step == .trial && selectedProduct == nil))
                    .animation(.appSnappy, value: model.canContinue)

                if let secondaryTitle {
                    Button(action: secondaryAction) {
                        Text(secondaryTitle)
                            .font(.rowDetail)
                            .frame(minHeight: Metrics.minTapTarget)
                    }
                    .tint(Palette.iron)
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .task(id: model.step) {
            guard model.step == .reminders else { return }
            notifications = await Reminders.authorizationStatus()
        }
        // Back from Settings with reminders switched on.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, model.step == .reminders else { return }
            Task { notifications = await Reminders.authorizationStatus() }
        }
        .alert("The purchase didn't go through", isPresented: $purchaseFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("You haven't been charged. Try again, or tap Not now and subscribe later in Settings.")
        }
    }

    private var primaryTitle: LocalizedStringResource {
        switch model.step {
        case .welcome: "Start my plan"
        case .moneyNow, .goal, .pain, .payRhythm: "Continue"
        case .bills: model.bills.isEmpty ? "No bills before payday" : "Count my bills"
        case .result: "Looks good"
        case .reminders:
            switch notifications {
            case .authorized, .provisional, .ephemeral: "Continue"
            case .denied: "Open Settings"
            default: "Turn on reminders"
            }
        case .trial: trialButtonTitle
        case .building: ""
        }
    }

    private var secondaryTitle: LocalizedStringResource? {
        switch model.step {
        case .reminders, .trial: "Not now"
        default: nil
        }
    }

    private func primaryAction() {
        switch model.step {
        case .reminders where notifications == .denied:
            // iOS won't ask twice. Send them to the switch, and let them carry on.
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                openURL(url)
            }
        case .reminders:
            Task {
                var allowed = await Reminders.isAllowed()
                if !allowed {
                    allowed = await Reminders.requestPermission()
                }
                if allowed {
                    await Reminders.reschedule(for: store)
                }
                model.next()
            }
        case .trial:
            Task { await buy() }
        default:
            model.next()
        }
    }

    private var selectedProduct: Product? {
        purchases.product(id: model.trialProductID)
    }

    /// "Start my free week" only when the App Store says this person gets a free trial.
    private var trialButtonTitle: LocalizedStringResource {
        if let days = selectedProduct?.freeTrialDays, purchases.isEligibleForTrial {
            days == 7 ? "Start my free week" : "Start my free ^[\(days) day](inflect: true)"
        } else {
            "Subscribe"
        }
    }

    private func buy() async {
        guard let product = selectedProduct else { return }
        model.isPurchasing = true
        defer { model.isPurchasing = false }
        do {
            let result = try await purchase(product)
            if await purchases.handle(result) {
                finish()
            }
        } catch {
            purchaseFailed = true
        }
    }

    private func secondaryAction() {
        switch model.step {
        case .trial: finish()
        default: model.next()
        }
    }
}
