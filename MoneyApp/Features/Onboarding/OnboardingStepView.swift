import SwiftUI

struct OnboardingStepView: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        switch model.step {
        case .welcome:
            WelcomeStep(model: model)
        case .goal:
            QuestionScaffold(title: "What do you want most?", subtitle: "Pick up to 2.") {
                ChoiceList(options: OnboardingGoal.allCases, isSelected: { model.goals.contains($0) }, toggle: model.toggleGoal)
            }
        case .pain:
            QuestionScaffold(title: "What makes money hard right now?", subtitle: nil) {
                ChoiceList(options: OnboardingPain.allCases, isSelected: { model.pain == $0 }, toggle: { model.pain = $0 })
            }
        case .payRhythm:
            QuestionScaffold(title: "How often are you paid?", subtitle: nil) {
                ChoiceList(options: PayRhythm.allCases, isSelected: { model.rhythm == $0 }, toggle: { model.rhythm = $0 })
                if model.rhythm != nil {
                    DatePicker("Next payday", selection: $model.nextPayday, in: Date.now..., displayedComponents: .date)
                        .font(.rowTitle)
                        .padding()
                        .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        case .moneyNow:
            MoneyNowStep(model: model)
        case .bills:
            QuestionScaffold(title: "Which bills come before payday?", subtitle: "We'll guess the amounts. You can fix them later.") {
                ChoiceList(options: BillPreset.allCases, isSelected: { model.bills.contains($0) }, toggle: model.toggleBill)
            }
        case .building:
            BuildingPlanStep(next: model.next)
        case .result:
            ResultStep(model: model)
        case .reminders:
            RemindersStep()
        case .trial:
            TrialStep(model: model)
        }
    }
}
