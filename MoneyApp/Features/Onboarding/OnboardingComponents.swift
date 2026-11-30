import SwiftUI

/// The big question and a line under it, at the top of a setup step.
struct StepHeader: View {
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.questionTitle)
                .lineHeight(.multiple(factor: 1.1))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.rowTitle)
                    .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                    .foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A capsule choice: black when picked, white otherwise.
struct OnboardingChip: View {
    let title: Text
    let isOn: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            title
                .font(.rowDetail.weight(.semibold))
                .foregroundStyle(isOn ? Palette.inkInverse : Palette.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: Metrics.minTapTarget - 8)
                .background(isOn ? Palette.ink : Palette.paper, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Four dots in the nav bar for the setup steps; the current one stretches.
struct SetupDots: View {
    let index: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { dot in
                Capsule()
                    .fill(dot <= index ? Palette.violetText : Palette.ash)
                    .frame(width: dot == index ? 22 : 8, height: 8)
            }
        }
        .animation(.appSmooth, value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Step \(index + 1) of \(count)"))
    }
}

/// The main button at the bottom of every step. Violet on light steps, white on dark ones.
struct OnboardingButton: View {
    let title: LocalizedStringResource
    let isDark: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.buttonLabel)
                .frame(maxWidth: .infinity, minHeight: Metrics.primaryButtonHeight - 20)
        }
        .buttonStyle(.glassProminent)
        .tint(isDark ? Palette.ink : Palette.violetText)
        .foregroundStyle(Palette.inkInverse)
        .controlSize(.large)
    }
}
