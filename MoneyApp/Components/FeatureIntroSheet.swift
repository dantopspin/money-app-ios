import SwiftUI

/// Apple's "Welcome to…" sheet (Games, Journal, Invites): an icon, a title,
/// three short points, a privacy note and Continue. Everything arrives in
/// order with a short rise. Used when joining a shared plan, and ready for
/// "What's new" once there's a version to describe.
/// Adapted from Balaji Venkatesh's Apple-style onboarding sample.
struct FeatureIntroSheet<Footer: View>: View {
    struct Point: Identifiable {
        let systemImage: String
        let title: LocalizedStringResource
        let detail: LocalizedStringResource
        var id: String { systemImage }
    }

    let systemImage: String
    let title: Text
    let points: [Point]
    @ViewBuilder let footer: Footer
    let onContinue: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 nothing, 1 icon, 2 title, 3… each point, last: footer and button.
    @State private var stage = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Image.app(systemImage)
                        .font(.heroSymbol)
                        .foregroundStyle(Palette.onTodayCard)
                        .frame(width: 96, height: 96)
                        .background(Palette.todayCard.gradient, in: .rect(cornerRadius: Metrics.cardRadius))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                        .accessibilityHidden(true)
                        .modifier(Reveal(isShown: stage >= 1, reduceMotion: reduceMotion))

                    title
                        .font(.questionTitle)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                        .modifier(Reveal(isShown: stage >= 2, reduceMotion: reduceMotion))

                    ForEach(points.indices, id: \.self) { index in
                        pointRow(points[index])
                            .modifier(Reveal(isShown: stage >= 3 + index, reduceMotion: reduceMotion))
                    }
                }
                .padding(.horizontal, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)

            VStack(alignment: .leading, spacing: 12) {
                footer
                PrimaryActionButton("Continue", action: onContinue)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .modifier(Reveal(isShown: stage >= 3 + points.count, reduceMotion: reduceMotion))
        }
        .frame(maxWidth: 480)
        .interactiveDismissDisabled(stage < 3 + points.count)
        .presentationSizing(.form)
        .task(id: reduceMotion) {
            await StagedReveal.run(from: stage, to: 3 + points.count, reduceMotion: reduceMotion) { next in
                try await Task.sleep(for: .seconds(next == 1 ? 0.3 : 0.12))
            } show: { next in
                if reduceMotion { stage = next } else { withAnimation(.appSmooth) { stage = next } }
            }
        }
    }

    private func pointRow(_ point: Point) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image.app(point.systemImage)
                .font(.title2)
                .symbolVariant(.fill)
                .foregroundStyle(Palette.violetText)
                .frame(width: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(point.title)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                Text(point.detail)
                    .font(.rowDetail)
                    .lineHeight(.multiple(factor: Metrics.readingLineHeight))
                    .foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The house entrance: fade with an 8 pt rise and a touch of blur. Opacity only under Reduce Motion.
private struct Reveal: ViewModifier {
    let isShown: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : 8)
            .blur(radius: isShown || reduceMotion ? 0 : 4)
    }
}

/// Shows stages one at a time, each after its pause. Cancelled, it stops where it is:
/// it never shows the next stage after its wait was cut short, and the next run
/// (the sheet appearing again) carries on from the stage already shown.
enum StagedReveal {
    @MainActor
    static func run(
        from stage: Int,
        to last: Int,
        reduceMotion: Bool,
        pause: (_ next: Int) async throws -> Void,
        show: (_ stage: Int) -> Void
    ) async {
        guard stage < last else { return }
        if reduceMotion {
            show(last)
            return
        }
        for next in (stage + 1)...last {
            do { try await pause(next) } catch { return }
            guard !Task.isCancelled else { return }
            show(next)
        }
    }
}
