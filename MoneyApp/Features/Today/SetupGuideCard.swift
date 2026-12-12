import SwiftUI

/// First-day guide: only progress we can verify from the current plan.
struct SetupGuideCard: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router

    @AppStorage("today.noBillsUntil") private var noBillsUntil = 0.0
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
                        Image.app(step.isDone ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(step.isDone ? Palette.ok : Palette.ash)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityValue(step.isDone ? Text("Done") : Text("Not done"))
                }
            }

            // Plain glass: the toolbar's Add is the screen's one tinted action.
            Button("Add a payment", action: router.presentAdd)
                .koppiGlassButton()
        }
        .padding()
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    private var steps: [SetupStep] {
        [
            SetupStep(title: "Choose a planning date", isDone: store.plan.end > store.plan.start),
            SetupStep(title: store.bills.isEmpty && noBillsUntil > store.now.timeIntervalSince1970 ? "No bills this period" : "Add your bills",
                      isDone: !store.bills.isEmpty || noBillsUntil > store.now.timeIntervalSince1970),
            SetupStep(title: "Add your first payment", isDone: !store.payments.isEmpty),
        ]
    }

    private var doneCount: Int {
        steps.count(where: \.isDone)
    }
}
