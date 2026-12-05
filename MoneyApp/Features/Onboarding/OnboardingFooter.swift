import SwiftUI

/// The bottom bar: one main button per screen, plus a quiet secondary link where needed.
struct OnboardingFooter: View {
    let model: OnboardingModel
    let finish: @MainActor () -> Void
    @Environment(MoneyStore.self) private var store
    private struct ReminderRequest: Equatable {
        let id = UUID()
        let visit: UUID
    }
    @State private var reminderRequest: ReminderRequest?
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
                    .disabled(model.step == .reminders && reminderRequest != nil)
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .onChange(of: model.visitID) { _, visit in
            if reminderRequest?.visit != visit { reminderRequest = nil }
        }
    }

    private var canContinue: Bool {
        model.canContinue
            && !model.isPurchasing
            && reminderRequest?.visit != model.visitID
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
        case .reminders: "Enable reminders"
        case .trial: "Continue"
        }
    }

    private var secondaryTitle: LocalizedStringResource? {
        switch model.step {
        case .welcome: "I already use another app"
        case .firstPayment where !model.hasFirstPayment: "Skip for now"
        case .reminders: "Skip for now"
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
            finish()
        default:
            model.next()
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
