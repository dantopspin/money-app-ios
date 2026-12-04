import SwiftUI

struct OnboardingStepView: View {
    @Bindable var model: OnboardingModel
    var onFinish: @MainActor () -> Void = {}

    var body: some View {
        switch model.step {
        case .welcome:
            WelcomeStep(model: model)
        case .card:
            CardStep(model: model)
        case .payday:
            PaydayStep(model: model)
        case .bills:
            BillsStep(model: model)
        case .reveal:
            RevealStep(model: model)
        case .firstPayment:
            FirstPaymentStep(model: model)
        case .reminders:
            RemindersStep()
        case .trial:
            TrialStep(model: model, onFinish: onFinish)
        }
    }
}
