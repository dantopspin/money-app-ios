import SwiftUI

/// First-week guide. Starts with two steps already done (endowed progress).
struct SetupGuideCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
            HStack {
                SectionHeader(title: "Get set up")
                Text("\(doneCount) of \(steps.count)")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }

            ProgressView(value: Double(doneCount), total: Double(steps.count))
                .tint(Palette.violet)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(steps) { step in
                    Label {
                        Text(step.title)
                            .font(.rowDetail)
                            .strikethrough(step.isDone)
                            .foregroundStyle(step.isDone ? Palette.iron : Palette.ink)
                    } icon: {
                        Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(step.isDone ? Palette.ok : Palette.ash)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
            }

            // Plain glass: the toolbar's Add is the screen's one tinted action.
            Button("Add a payment", action: router.presentAdd)
                .buttonStyle(.glass)
        }
        .padding()
        .background(Palette.bone, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    private var steps: [SetupStep] {
        [
            SetupStep(title: "Tell us about payday", isDone: true),
            SetupStep(title: "Add your bills", isDone: !store.bills.isEmpty),
            SetupStep(title: "Add your first payment", isDone: !store.payments.isEmpty),
            SetupStep(title: "Check 3 caught payments", isDone: false),
            SetupStep(title: "Put the widget on your Home Screen", isDone: false),
            SetupStep(title: "Look back at your first week", isDone: false),
        ]
    }

    private var doneCount: Int {
        steps.count(where: \.isDone)
    }
}
