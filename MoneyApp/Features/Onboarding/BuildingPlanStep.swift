import SwiftUI

/// "Building your plan…" with 4 steps. The maths has already run; this is a short,
/// honest beat so the result lands. Each step ticks with a haptic.
struct BuildingPlanStep: View {
    let next: @MainActor () -> Void
    @State private var doneCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let steps: [LocalizedStringResource] = [
        "Adding up your money",
        "Counting your bills",
        "Finding payday",
        "Working out your daily number",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Building your plan…")
                .font(.questionTitle)
                    .lineHeight(.multiple(factor: 1.1))
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 18) {
                ForEach(steps.indices, id: \.self) { index in
                    HStack(spacing: 14) {
                        ZStack {
                            if index < doneCount {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Palette.ok)
                                    // The tick draws itself in, like a pen stroke.
                                    .transition(.symbolEffect(.drawOn))
                            } else if index == doneCount {
                                ProgressView()
                            } else {
                                Image(systemName: "circle")
                                    .foregroundStyle(Palette.ash)
                            }
                        }
                        .font(.title3)
                        .frame(width: 28, height: 28)

                        Text(steps[index])
                            .font(.rowTitle)
                            .foregroundStyle(index <= doneCount ? Palette.ink : Palette.iron)
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .haptic(.impact(weight: .light), trigger: doneCount)
        .task(run)
    }

    private func run() async {
        let pause: Duration = reduceMotion ? .milliseconds(250) : .milliseconds(450)
        for _ in steps {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            withAnimation(.appSnappy) { doneCount += 1 }
        }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        next()
    }
}
