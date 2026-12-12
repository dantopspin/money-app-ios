import SwiftUI

/// "When do you get paid next?"
///
/// Motion: your card shrinks to the top of the screen (`OnboardingHero.money`), so the
/// money the date is about stays in view. The calendar arrives as the calendar icon:
/// a tile that opens out into the date picker (`matchedGeometryEffect`), once per
/// onboarding. After that, every date change bounces the icon by the summary line.
struct PaydayStep: View {
    @Bindable var model: OnboardingModel
    /// The tile has opened into the calendar.
    @State private var isCalendarOpen = false
    @Namespace private var calendar
    @Environment(\.heroNamespace) private var heroes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                OnboardingMiniCard(
                    name: AppLanguage.localized("Available for spending", locale: locale),
                    balance: model.formatted(model.available, locale: locale),
                    tint: model.cardTint,
                    hero: heroes?.hero(OnboardingHero.money)
                )

                StepHeader(title: "How long should this money last?", subtitle: "Choose your next income date or a planning date if income varies.")

                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(PayRhythm.allCases) { rhythm in
                            let title: LocalizedStringResource = rhythm == .monthly ? "Every month" : rhythm.title
                            OnboardingChip(title: Text(AppLanguage.localized(title, locale: locale)), isOn: model.rhythm == rhythm) {
                                withAnimation(.appSnappy) { model.rhythm = rhythm }
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)

                if model.rhythm == .monthly {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach([1, 5, 10, 15, 25, 31], id: \.self) { day in
                                OnboardingChip(title: day == 31 ? Text("Last day") : Text(String(day)), isOn: model.plan.monthlyAnchorDay == day) {
                                    model.chooseMonthlyDay(day)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                calendarArea

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { paydaySummary }
                    VStack(alignment: .leading, spacing: 6) { paydaySummary }
                }
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(reduceMotion ? nil : .appSnappy, value: model.nextPayday)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .softTopEdge()
        .haptic(.selection, trigger: model.nextPayday)
        .task {
            guard !isCalendarOpen else { return }
            guard model.isFirstVisit(.payday), !reduceMotion else {
                isCalendarOpen = true
                return
            }
            await Animation.appExpand.delay(0.3).run { isCalendarOpen = true }
        }
    }

    @ViewBuilder
    private var paydaySummary: some View {
                    Image.app("calendar")
                        .font(.rowValue)
                        .foregroundStyle(Palette.violetText)
                        .symbolEffect(.bounce, options: .nonRepeating, value: model.nextPayday)
                        .symbolEffectsRemoved(reduceMotion)
                        .accessibilityHidden(true)
                    Text(model.nextPayday, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        .font(.rowValue)
                    Text("· ^[\(model.daysToPayday) day](inflect: true) from today")
                        .font(.rowTitle)
                        .foregroundStyle(Palette.iron)
    }

    /// The calendar tile, then the calendar it opens into. The paper background is the
    /// shared element; the picker fades in on it as it grows.
    @ViewBuilder
    private var calendarArea: some View {
        if isCalendarOpen {
            DatePicker("Planning date", selection: $model.nextPayday, in: model.tomorrow..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Palette.violetText)
                .padding(8)
                .background {
                    if reduceMotion {
                        RoundedRectangle(cornerRadius: Metrics.cardRadius)
                            .fill(Palette.paper)
                    } else {
                        RoundedRectangle(cornerRadius: Metrics.cardRadius)
                            .fill(Palette.paper)
                            .matchedGeometryEffect(id: "calendar", in: calendar)
                    }
                }
                .transition(.opacity)
        } else {
            let tile = RoundedRectangle(cornerRadius: Metrics.iconTileRadius)
                .fill(Palette.paper)
                .overlay {
                    Image.app("calendar")
                        .font(.heroSymbol)
                        .foregroundStyle(Palette.violetText)
                }
                .frame(width: 72, height: 72)
            Group {
                if reduceMotion {
                    tile
                } else {
                    tile.matchedGeometryEffect(id: "calendar", in: calendar)
                }
            }
            .transition(.opacity)
            .accessibilityHidden(true)
        }
    }
}
