import SwiftUI

/// The peak of onboarding: your own money turns into your daily number in front of
/// you, with every step of the sum visible as a change to one object.
///
/// 1. **Arrive.** The money card from Bills lands here (`OnboardingHero.money`):
///    "On your card £1,240".
/// 2. **Bills out.** The red bill segments leave the bar and the free part widens to
///    fill it: "Bills before payday −£600".
/// 3. **Divide.** Gaps open in what's free, one slice per day: "Days until payday ÷ 13".
/// 4. **Today.** The first slice lifts off the bar and becomes the fill of Today's bar
///    (`OnboardingHero.day`) under the number, which rolls up to the daily amount. It is
///    drawn exactly as Today draws it, and it carries on into First payment and Today.
///
/// Real numbers, no fake "calculating" wait. Each beat starts when the previous one's
/// animation finishes (`Animation.run`), with a short pause to read it: about 2.2 s in all.
/// The footer button works throughout. With Reduce Motion or VoiceOver the finished sum
/// shows at once, and VoiceOver reads it as one sentence.
struct RevealStep: View {
    let model: OnboardingModel

    private enum Beat: Int, Comparable {
        case arrived, billsOut, divided, today
        static func < (lhs: Beat, rhs: Beat) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    @State private var beat = Beat.arrived
    private enum Playback: Equatable { case idle, playing(UUID), finished }
    @State private var playback = Playback.idle
    @State private var scroll = ScrollPosition(edge: .top)
    @Environment(\.heroNamespace) private var heroes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.billsExceedMoney {
                    overBudget
                } else {
                    sum
                    figureCard
                    if beat != .today {
                        Button("Show result now") {
                            playback = .finished
                            beat = .today
                        }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .scrollPosition($scroll)
        .scrollBounceBehavior(.basedOnSize)
        .task(id: reduceMotion || voiceOver) { await play() }
        .haptic(.impact(weight: .light), trigger: beat) { _, next in next == .billsOut || next == .divided }
        .haptic(.success, trigger: beat == .today) { _, isToday in isToday }
    }

    // MARK: The sum

    private var sum: some View {
        VStack(alignment: .leading, spacing: 12) {
            MoneyAllocationCard(
                caption: AppLanguage.localized("\(AppLanguage.localized("Available for spending", locale: locale)) \(model.formatted(model.available, locale: locale)) − bills", locale: locale),
                balance: model.available,
                bills: model.previewBills,
                days: model.daysToPayday,
                format: { model.formatted($0, locale: locale) },
                stage: allocationStage,
                hero: heroes?.hero(OnboardingHero.money),
                dayHero: beat < .today ? heroes?.hero(OnboardingHero.day) : nil
            )
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                line(label: "Available for spending", value: model.formatted(model.available, locale: locale), color: Palette.ink)
                line(label: "Bills before payday", value: "−" + model.formatted(model.billsTotal, locale: locale), color: Palette.careText)
                    .opacity(beat >= .billsOut ? 1 : 0)
                line(label: "Days until payday", value: "÷ \(model.daysToPayday)", color: Palette.ink)
                    .opacity(beat >= .divided ? 1 : 0)
            }
            .accessibilityHidden(true)
        }
        // The whole sum, once, in reading order, whatever beat the picture is on.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(model.formatted(model.available, locale: locale)) on your card, minus \(model.formatted(model.billsTotal, locale: locale)) of bills before payday, over \(model.daysToPayday) days."))
    }

    private var allocationStage: MoneyAllocationCard.Stage {
        switch beat {
        case .arrived: .allocated
        case .billsOut: .billsOut
        case .divided: .divided
        case .today: .todayLifted
        }
    }

    private func line(label: LocalizedStringKey, value: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.rowTitle)
                .foregroundStyle(Palette.iron)
            Spacer(minLength: 8)
            Text(value)
                .font(.sectionTitle)
                .foregroundStyle(color)
        }
    }

    // MARK: Today's number

    private var figureCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            OnboardingFigure(
                title: Text("You can spend today"),
                amount: model.formatted(beat >= .today ? model.allowance.dailyAmount : 0, locale: locale),
                value: beat >= .today ? model.allowance.dailyAmount : 0,
                progress: beat >= .today ? 1 : 0,
                showsAmount: beat >= .today,
                barHero: beat >= .today ? heroes?.hero(OnboardingHero.day) : nil
            )
            Text("Spend under it and payday comes with money left. Spend less today, and tomorrow's number goes up.")
                .font(.rowDetail)
                .readingLineHeight(Metrics.readingLineHeight)
                .foregroundStyle(Palette.iron)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .hero(heroes?.hero(OnboardingHero.figure))
        // The empty track waits from the divide on, so the day has somewhere to land.
        // The amount stays hidden until then: never "You can spend £0".
        .opacity(beat >= .divided ? 1 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(beat < .today)
    }

    private var overBudget: some View {
        ContentUnavailableView {
            if model.shortfall > 0 {
                Label("Shortfall", systemImage: "exclamationmark.triangle")
                Text(model.formatted(model.shortfall, locale: locale))
            } else {
                Label("No daily spending available", systemImage: "calendar")
            }
        } description: {
            Text("You can continue or adjust the plan.")
        } actions: {
            Button("Change accounts", action: model.goToCards)
            Button("Change bills", action: model.goToBills)
                .koppiGlassProminentButton()
        }
    }

    // MARK: The beats

    private func play() async {
        guard !model.billsExceedMoney else { return }
        if reduceMotion || voiceOver || !model.isFirstVisit(.reveal) {
            beat = .today
            playback = .finished
            return
        }
        guard playback != .finished else { return }
        let session = UUID()
        playback = .playing(session)
        beat = .arrived
        defer {
            if playback == .playing(session) {
                playback = .idle
                beat = .arrived
            }
        }
        #if DEBUG
        // CI photographs each step a few seconds after launch: show the finished sum.
        if UserDefaults.standard.string(forKey: "screenshotOnboardingStep") != nil {
            beat = .today
            playback = .finished
            return
        }
        #endif
        // Beat 1 waits for the money card to land from Bills (one step transition).
        await Animation.appExpand.delay(0.45).run { beat = .billsOut }
        guard !Task.isCancelled, playback == .playing(session) else { return }
        await Animation.appExpand.delay(0.2).run { beat = .divided }
        guard !Task.isCancelled, playback == .playing(session) else { return }
        await Animation.appHero.delay(0.25).run {
            beat = .today
            // On a small screen the number may sit below the fold: bring it up as it lands.
            scroll.scrollTo(edge: .bottom)
        }
        guard !Task.isCancelled, playback == .playing(session) else { return }
        playback = .finished
    }
}
