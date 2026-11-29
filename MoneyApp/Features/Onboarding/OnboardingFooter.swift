import SwiftUI
import UserNotifications

/// The bottom bar: one main button per screen, plus a quiet secondary link where needed.
struct OnboardingFooter: View {
    let model: OnboardingModel
    let finish: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 4) {
            switch model.step {
            case .building:
                EmptyView()
            case .result where model.billsExceedMoney:
                EmptyView()
            default:
                PrimaryActionButton(primaryTitle, action: primaryAction)
                    .disabled(!model.canContinue)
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
    }

    private var primaryTitle: LocalizedStringResource {
        switch model.step {
        case .welcome: "Start my plan"
        case .moneyNow, .goal, .pain, .payRhythm: "Continue"
        case .bills: model.bills.isEmpty ? "No bills before payday" : "Count my bills"
        case .result: "Looks good"
        case .reminders: "Turn on reminders"
        case .trial: "Start my free week"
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
        case .reminders:
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
                model.next()
            }
        case .trial:
            // StoreKit purchase goes here once products exist.
            finish()
        default:
            model.next()
        }
    }

    private func secondaryAction() {
        switch model.step {
        case .trial: finish()
        default: model.next()
        }
    }
}
