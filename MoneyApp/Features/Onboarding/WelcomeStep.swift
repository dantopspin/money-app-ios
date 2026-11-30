import SwiftUI

/// The promise, shown before anything is asked: three cards fan in, Wallet style
/// (after Kavsoft's AWCAnimation stack), and the top one counts up to a daily number.
struct WelcomeStep: View {
    let model: OnboardingModel
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                cardFan
                    .frame(maxWidth: .infinity)
                    .frame(height: 300)
                    .padding(.top, 24)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Know what you can spend today.")
                        .font(.medeo(36, weight: .semibold, relativeTo: .largeTitle))
                        .lineHeight(.multiple(factor: 1.05))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Bills come off before they happen. You get one number every morning, and it's safe to spend.")
                        .font(.rowTitle)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .opacity(isShown ? 1 : 0)
                .offset(y: isShown || reduceMotion ? 0 : 16)
                .animation(.appHero.delay(reduceMotion ? 0 : 0.35), value: isShown)
            }
            .padding(.horizontal, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { isShown = true }
    }

    private var cardFan: some View {
        ZStack {
            fanCard(.bone, title: "Cash", order: 0, angle: -7, y: -44)
            fanCard(.mint, title: "Savings", order: 1, angle: 5, y: -12)
            promiseCard
                .rotationEffect(.degrees(isShown ? -2 : 0))
                .offset(y: isShown || reduceMotion ? 36 : 320)
                .opacity(isShown ? 1 : 0)
                .animation(reduceMotion ? .appSmooth : .appCard.delay(0.18), value: isShown)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Example: you can spend \(exampleAmount) today"))
    }

    private func fanCard(_ tint: Card.Tint, title: LocalizedStringKey, order: Int, angle: Double, y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Metrics.cardRadius)
            .fill(tint.background)
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(.rowTitle)
                    .foregroundStyle(tint.foreground)
                    .padding(18)
            }
            .frame(width: 300, height: 186)
            .shadow(color: Palette.obsidian.opacity(0.35), radius: 20, y: 12)
            .rotationEffect(.degrees(isShown ? angle : 0))
            .offset(y: isShown || reduceMotion ? y : 320)
            .opacity(isShown ? 1 : 0)
            .animation(reduceMotion ? .appSmooth : .appCard.delay(Double(order) * 0.09), value: isShown)
    }

    private var promiseCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Today")
                .font(.rowTitle)
            Spacer(minLength: 0)
            Text("You can spend")
                .font(.rowDetail)
            Text(isShown ? exampleAmount : Money(minorUnits: 0, currencyCode: model.currencyCode).formatted(locale: locale, showsFraction: false))
                .font(.medeo(40, weight: .semibold, relativeTo: .largeTitle))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .rollingNumber(isShown ? exampleMinorUnits : 0)
                .animation(.appHero.delay(reduceMotion ? 0 : 0.5), value: isShown)
        }
        .foregroundStyle(Card.Tint.violet.foreground)
        .padding(18)
        .frame(width: 300, height: 186, alignment: .leading)
        .background(Card.Tint.violet.background, in: .rect(cornerRadius: Metrics.cardRadius))
        .shadow(color: Palette.obsidian.opacity(0.4), radius: 24, y: 14)
    }

    /// A believable daily number in the person's own currency.
    private var exampleMinorUnits: Int {
        let whole: Int = switch model.currencyCode {
        case "KZT": 26_400
        case "RUB": 4_800
        case "UZS": 600_000
        case "INR": 4_000
        case "JPY": 7_000
        case "TRY": 1_900
        default: 48
        }
        return whole * Int(pow(10, Double(CurrencyInfo.fractionDigits(for: model.currencyCode))))
    }

    private var exampleAmount: String {
        Money(minorUnits: exampleMinorUnits, currencyCode: model.currencyCode).formatted(locale: locale, showsFraction: false)
    }
}
