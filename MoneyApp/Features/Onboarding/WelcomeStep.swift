import SwiftUI

/// The promise, shown before anything is asked, as a small story of clarity: three
/// cards land scattered, the top one counts up to a daily number, and as it lands the
/// loose cards square up into a tidy stack behind it. Many balances → one number.
/// Each beat starts when the last one finishes (`Animation.run`), never on a timer.
/// The top card is Today's own card (`TodayCardSurface`, the same words and layout),
/// so the first screen shows the app as it is. It is the hero that becomes your card
/// on the next step.
struct WelcomeStep: View {
    private enum Phase: Int, Comparable {
        case initial, shown, counted, settled
        static func < (lhs: Phase, rhs: Phase) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let model: OnboardingModel
    @State private var showDemo = false
    @State private var phase: Phase = .initial
    private var isShown: Bool { phase >= .shown }
    private var isCounted: Bool { phase >= .counted }
    private var isSettled: Bool { phase >= .settled }
    @Environment(\.heroNamespace) private var heroes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                cardFan
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                    .padding(.top, 24)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Know what you can spend today.")
                        .font(.displayTitle)
                        .tracking(-0.5)
                        .readingLineHeight(1.05)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("One safe number every morning. Bills are set aside before they're due.")
                        .font(.rowTitle)
                        .readingLineHeight(Metrics.readingLineHeight)
                        .foregroundStyle(Palette.iron)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Try a demo") { showDemo = true }
                        .frame(minHeight: Metrics.minTapTarget)
                }
                .opacity(isShown ? 1 : 0)
                .offset(y: isShown || reduceMotion ? 0 : 16)
                .animation(.appHero.delay(reduceMotion ? 0 : 0.35), value: isShown)
            }
            .padding(.horizontal)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task { await play() }
        .sheet(isPresented: $showDemo) { SetupDemo(currency: model.currencyCode) }
    }

    private func play() async {
        guard phase == .initial else { return }
        phase = .shown
        if reduceMotion {
            phase = .settled
            return
        }
        // The number starts as the top card lands (its fly-in is 0.18 s late, 0.35 s long).
        await Animation.appHero.delay(0.45).run { phase = .counted }
        guard !Task.isCancelled else { return }
        await Animation.appCard.run { phase = .settled }
    }

    private var cardFan: some View {
        ZStack {
            // Settled, each back card shows a 48 pt strip: enough for its name, as on Today.
            // Settled, the strips sit 54 pt apart above Today's card, as on Today.
            fanCard(.sun, title: "Cash", order: 0, angle: -7, y: -44, settledY: -71)
            fanCard(.mint, title: "Savings", order: 1, angle: 5, y: -12, settledY: -17)
            promiseCard
                .hero(heroes?.hero(OnboardingHero.money))
                .rotationEffect(.degrees(isShown && !isSettled ? -2 : 0))
                .offset(y: isShown || reduceMotion ? 51 : 320)
                .opacity(isShown ? 1 : 0)
                .animation(reduceMotion ? .appSmooth : .appCard.delay(0.18), value: isShown)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Example: you can spend \(exampleAmount) today"))
    }

    private func fanCard(_ tint: Card.Tint, title: LocalizedStringKey, order: Int, angle: Double, y: CGFloat, settledY: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Metrics.cardRadius)
            .fill(tint.surfaceGradient(increasedContrast: contrast == .increased))
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.cardRadius)
                    .fill(tint.surfaceSheen(dark: scheme == .dark, increasedContrast: contrast == .increased))
            }
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                    .strokeBorder(CardSurfaceStyle.highlight, lineWidth: 1)
                    .opacity(contrast == .increased ? 0 : 1)
            }
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(.rowTitle)
                    .foregroundStyle(tint.foreground)
                    .padding(18)
            }
            .frame(maxWidth: 340)
            .frame(height: 186)
            .modifier(CardElevation())
            // Scattered while the number is unknown; squared up, Today-style, once it lands.
            .rotationEffect(.degrees(isShown && !isSettled ? angle : 0))
            .offset(y: isSettled ? settledY : (isShown || reduceMotion ? y : 320))
            .opacity(isShown ? 1 : 0)
            .animation(reduceMotion ? .appSmooth : .appCard.delay(Double(order) * 0.09), value: isShown)
    }

    /// Today's card as it will look, with a believable example: the number counts
    /// up, the bar fills with it, and the footer shows the daily amount.
    private var promiseCard: some View {
        let increased = contrast == .increased
        let secondary = increased ? Palette.onTodayCard : Palette.onTodayCardSecondary
        let shown = isCounted ? exampleMinorUnits : 0
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Today")
                    .font(.rowValue)
                Spacer(minLength: 8)
                Text("\(Self.exampleDays) days to payday")
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Palette.onTodayCard.opacity(0.16), in: .capsule)
            }
            // Rolls inside the beat's own animation (no animation modifier of its own here).
            BalanceTypography.text(Money(minorUnits: shown, currencyCode: model.currencyCode),
                                   locale: locale, primary: Palette.onTodayCard, secondary: secondary,
                                   increasedContrast: increased)
                .font(.screenValue)
                .tracking(-0.5)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(shown)))
                .padding(.top, 12)
            Text("left to spend today")
                .font(.rowDetail)
                .foregroundStyle(secondary)
                .padding(.top, 2)
            Spacer(minLength: 12)
            Capsule()
                .fill(Palette.onTodayCard.opacity(0.22))
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(Palette.onTodayCard)
                        .frame(maxWidth: isCounted ? .infinity : 0)
                }
                .clipShape(.capsule)
            HStack(spacing: 8) {
                Text("\(format(0)) spent")
                Spacer(minLength: 8)
                Text("\(format(exampleMinorUnits)) a day")
            }
            .font(.rowDetail)
            .foregroundStyle(secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.top, 8)
        }
        .foregroundStyle(Palette.onTodayCard)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: 340, alignment: .leading)
        // Grows with large text rather than clipping it; 212 pt at default sizes.
        .frame(minHeight: 212, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background { TodayCardSurface() }
    }

    /// The example's days to payday, as in the worked example the rest of the app uses.
    private static let exampleDays = 13

    private func format(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: model.currencyCode).formatted(locale: locale)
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
        Money(minorUnits: exampleMinorUnits, currencyCode: model.currencyCode).formatted(locale: locale)
    }
}

private struct SetupDemo: View {
    @Environment(\.dismiss) private var dismiss
    @State private var demo: OnboardingModel

    init(currency: String) {
        let sample = OnboardingModel(currencyCode: currency)
        sample.balance = AmountInput(fractionDigits: sample.balance.fractionDigits, text: "1200")
        _demo = State(initialValue: sample)
    }

    var body: some View {
        NavigationStack {
            FirstPaymentStep(model: demo)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
