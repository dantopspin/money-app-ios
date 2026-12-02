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
    /// True while iOS shows the notification prompt, so a second tap can't ask twice.
    @State private var isAskingForReminders = false
    /// Re-running onboarding, or a "Don't Allow" from before, changes what the button can do.
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    /// "I already use another app": RootView opens Import once setup is done.
    @AppStorage("importAfterOnboarding") private var importAfterOnboarding = false

    var body: some View {
        VStack(spacing: 4) {
            if showsButtons {
                OnboardingButton(
                    title: primaryTitle,
                    isDark: model.step.isDark,
                    isEnabled: canContinue,
                    action: primaryAction
                )

                if let secondaryTitle {
                    Button(action: secondaryAction) {
                        Text(secondaryTitle)
                            .font(.rowDetail)
                            .frame(minHeight: Metrics.minTapTarget)
                    }
                    // Ash on the dark steps measured 1.6:1 — a control you could
                    // not see, and on Welcome the only way past the paywall.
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
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, model.step == .reminders else { return }
            Task { notifications = await Reminders.authorizationStatus() }
        }
        .alert("The purchase didn't go through", isPresented: $purchaseFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("You haven't been charged. Try again, or keep the free version and subscribe later in Settings.")
        }
    }

    private var canContinue: Bool {
        model.canContinue
            && !model.isPurchasing
            && !isAskingForReminders
            && !(model.step == .trial && selectedProduct == nil)
    }

    /// The number screen hides the buttons when bills are more than the money: its own "Change bills" leads.
    private var showsButtons: Bool {
        !(model.step == .reveal && model.billsExceedMoney)
    }

    private var primaryTitle: LocalizedStringResource {
        switch model.step {
        case .welcome: "Set up in a minute"
        case .card, .payday: "Next"
        case .bills: model.bills.isEmpty ? "No bills before payday" : "Next"
        case .reveal: "Log a payment"
        case .firstPayment: model.hasFirstPayment ? "Nice. Next" : "Next"
        case .reminders:
            switch notifications {
            case .authorized, .provisional, .ephemeral: "Next"
            case .denied: "Open Settings"
            default: "Turn on reminders"
            }
        case .trial: trialButtonTitle
        }
    }

    private var secondaryTitle: LocalizedStringResource? {
        switch model.step {
        case .welcome: "I already use another app"
        case .firstPayment where !model.hasFirstPayment: "Skip for now"
        case .reminders: "Not now"
        case .trial: "Keep the free version"
        default: nil
        }
    }

    private func primaryAction() {
        switch model.step {
        case .welcome:
            importAfterOnboarding = false
            model.next()
        case .reveal:
            model.finishReveal(in: store)
        case .reminders where notifications == .denied:
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                openURL(url)
            }
        case .reminders:
            guard !isAskingForReminders else { return }
            isAskingForReminders = true
            let visit = model.visitID
            Task {
                defer { isAskingForReminders = false }
                var allowed = await Reminders.isAllowed()
                if !allowed {
                    allowed = await Reminders.requestPermission()
                }
                if allowed {
                    await Reminders.reschedule(for: store)
                }
                // The person may have gone back while iOS was asking.
                guard !Task.isCancelled, model.step == .reminders, model.visitID == visit else { return }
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
        case .welcome:
            // Setup still comes first: the number needs a card, payday and bills.
            // Import follows, into the card you just made.
            importAfterOnboarding = true
            model.next()
        default: model.next()
        }
    }
}
