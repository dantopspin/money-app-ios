import SwiftUI

struct PaydayStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StepHeader(title: "When do you get paid next?", subtitle: "Your money has to last until then.")

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(PayRhythm.allCases) { rhythm in
                            OnboardingChip(title: Text(rhythm.title), isOn: model.rhythm == rhythm) {
                                withAnimation(.appSnappy) { model.rhythm = rhythm }
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)

                DatePicker("Next payday", selection: $model.nextPayday, in: model.tomorrow..., displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Palette.violetText)
                    .padding(8)
                    .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))

                HStack(spacing: 6) {
                    Text(model.nextPayday, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        .font(.rowValue)
                    Text("· ^[\(model.daysToPayday) day](inflect: true) from today")
                        .font(.rowTitle)
                        .foregroundStyle(Palette.iron)
                }
                .contentTransition(.numericText())
                .animation(.appSnappy, value: model.nextPayday)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .softTopEdge()
        .haptic(.selection, trigger: model.nextPayday)
    }
}
