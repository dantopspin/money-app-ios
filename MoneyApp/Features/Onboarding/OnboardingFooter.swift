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
    private struct ReminderRequest: Equatable {
        let id = UUID()
        let visit: UUID
    }
    @State private var reminderRequest: ReminderRequest?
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
        .onChange(of: model.visitID) { _, visit in
            if reminderRequest?.visit != visit { reminderRequest = nil }
        }
        .task(id: model.visitID) {
            guard model.step == .reminders else { return }
            let visit = model.visitID
            let status = await Reminders.authorizationStatus()
            guard !Task.isCancelled, model.visitID == visit else { return }
            notifications = status
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, model.step == .reminders else { return }
            let visit = model.visitID
            Task {
                let status = await Reminders.authorizationStatus()
                guard model.visitID == visit else { return }
                notifications = status
            }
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
            && reminderRequest?.visit != model.visitID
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
            guard reminderRequest?.visit != model.visitID else { return }
            let request = ReminderRequest(visit: model.visitID)
            reminderRequest = request
            Task {
                defer { if reminderRequest == request { reminderRequest = nil } }
                var allowed = await Reminders.isAllowed()
                if !allowed {
                    allowed = await Reminders.requestPermission()
                }
                if allowed {
                    await Reminders.reschedule(for: store)
                }
                // The person may have gone back while iOS was asking.
                guard !Task.isCancelled, reminderRequest == request else { return }
                model.completeReminderRequest(visit: request.visit)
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
        case .reminders:
            reminderRequest = nil
            model.next()
        case .welcome:
            // Setup still comes first: the number needs a card, payday and bills.
            // Import follows, into the card you just made.
            importAfterOnboarding = true
            model.next()
        default: model.next()
        }
    }
}
