import SwiftUI

/// Apple's "Welcome to…" sheet (Games, Journal, Invites): an icon or visual preview,
/// a title, three short points, a privacy note and Continue. Everything arrives in
/// order with a short rise. Used when joining a shared plan, and ready for
/// "What's new" once there's a version to describe.
/// Adapted from Balaji Venkatesh's Apple-style onboarding sample.
struct FeatureIntroSheet<Hero: View, Footer: View>: View {
    struct Point: Identifiable {
        let systemImage: String
        let title: LocalizedStringResource
        let detail: LocalizedStringResource
        var id: String { systemImage }
    }

    let systemImage: String?
    let title: Text
    let points: [Point]
    @ViewBuilder let hero: Hero
    @ViewBuilder let footer: Footer
    let onContinue: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 nothing, 1 hero, 2 title, 3… each point, last: footer and button.
    @State private var stage = 0

    init(
        title: Text,
        points: [Point],
        @ViewBuilder hero: () -> Hero,
        @ViewBuilder footer: () -> Footer,
        onContinue: @escaping @MainActor () -> Void
    ) {
        self.systemImage = nil
        self.title = title
        self.points = points
        self.hero = hero()
        self.footer = footer()
        self.onContinue = onContinue
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    heroHeader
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
            let last = 3 + points.count
            if reduceMotion {
                stage = last
                return
            }
            guard stage < last else { return }
            let start = max(1, stage + 1)
            for next in start...last {
                try? await Task.sleep(for: .seconds(next == 1 ? 0.3 : 0.12))
                guard !Task.isCancelled else { return }
                withAnimation(.appSmooth) { stage = next }
            }
        }
    }

    @ViewBuilder
    private var heroHeader: some View {
        if let systemImage {
            Image.app(systemImage)
                .font(.heroSymbol)
                .foregroundStyle(Palette.inkInverse)
                .frame(width: 96, height: 96)
                .background(Palette.violet.gradient, in: .rect(cornerRadius: Metrics.cardRadius))
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .accessibilityHidden(true)
        } else {
            hero
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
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

extension FeatureIntroSheet where Hero == EmptyView {
    init(
        systemImage: String,
        title: Text,
        points: [Point],
        @ViewBuilder footer: () -> Footer,
        onContinue: @escaping @MainActor () -> Void
    ) {
        self.systemImage = systemImage
        self.title = title
        self.points = points
        self.hero = EmptyView()
        self.footer = footer()
        self.onContinue = onContinue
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
