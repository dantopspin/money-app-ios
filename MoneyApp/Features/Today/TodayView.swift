import SwiftUI
import TipKit
import StoreKit
import UIKit

/// "How much can I spend today?"
struct TodayView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @State private var reviewTask: Task<Void, Never>?
    @State private var reviewState = TodayReviewState.idle
    /// The card raised in the stack, if any.
    @State private var raisedCard: CardFilter?
    @State private var paydayPromptState = PaydayPromptState.idle
    /// Today's one sheet: a card's editor, or Add filled in from Log again.
    @State private var sheet: TodaySheet?
    /// How far the page is pulled down past its top; only the card stack reads it.
    @State private var stretch = StackStretch()
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @Environment(\.zoomNamespace) private var rootZoom
    @Namespace private var localZoom
    @State private var tour = TourModel()
    @State private var isTourShown = false
    @State private var visibleFrame: CGRect = .zero
    @AppStorage("today.balanceCheckDate") private var later = 0.0
    @AppStorage("today.setupDate") private var setup = 0.0
    @AppStorage("today.noBillsUntil") private var noBillsUntil = 0.0
    @AppStorage("today.checkedAccounts") private var checks = Data()
    @AppStorage("today.maskBalances") private var maskBalances = false
    @AppStorage("today.billsTipDismissed") private var billsTipDismissed = false
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The phone's tilt for the stack's cards. Runs only while Today is what you see.
    @State private var tilt = DeviceTilt()

    private func paydayPrompt(_ amount: Money) -> some View {
        let card = store.paydayIncomeCard
        return VStack(alignment: .leading, spacing: 8) {
            Text("Did your pay arrive?")
                .font(.rowValue)
                .accessibilityAddTraits(.isHeader)
            Text(maskBalances ? "••••••" : amount.formatted(locale: locale))
                .accessibilityLabel(maskBalances ? Text("Hidden") : Text(amount.formatted(locale: locale)))
                .font(.questionTitle)
                .layoutPriority(1)
                .fixedSize(horizontal: false, vertical: true)
            Text("Based on the pay you recorded last period.")
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            if let card {
                Button {
                    guard !maskBalances else {
                        maskBalances = false
                        return
                    }
                    paydayPromptState.record(success: store.logPaydayIncome(cardID: card.id, amount: amount))
                    if paydayPromptState == .idle, case .saved(let payment) = store.lastChange {
                        scheduleReview(trigger: .paydayConfirmed, paymentID: payment.id)
                    }
                } label: {
                    Text(maskBalances ? "Reveal amount" : "Log to \(card.name)")
                        .font(.rowTitle)
                        .foregroundStyle(Palette.violetText)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                        .background(Palette.lavender, in: .capsule)
                }
                .buttonStyle(.pressableAction)
                if !maskBalances {
                    Button("Edit amount or account") {
                        guard store.paydayIncomeSuggestion == amount, store.paydayIncomeCard?.id == card.id else { return }
                        sheet = .quickLog(Payment(kind: .moneyIn, amount: amount, category: .income,
                                                  cardID: card.id, note: AppLanguage.localized("Payday", locale: locale),
                                                  date: store.now))
                    }
                    .frame(minHeight: Metrics.minTapTarget)
                }
            } else {
                Text("Add income manually to a card in the right currency.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
            if paydayPromptState == .failed {
                Text("Couldn't log income. Try again.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.careText)
            }
            Button("Not now") {
                paydayPromptState = .idle
                store.dismissPaydayIncomeSuggestion()
            }
            .font(.rowDetail)
            .frame(minHeight: Metrics.minTapTarget)
            .tint(Palette.iron)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    private func balanceCheck(for card: Card) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Does this balance look right?")
                    .font(.rowTitle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    later = store.now.timeIntervalSince1970
                } label: {
                    Image.app("xmark")
                        .foregroundStyle(Palette.iron)
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                }
                .buttonStyle(.pressableAction)
                .accessibilityLabel(Text("Dismiss tip"))
            }
            Text(verbatim: card.name)
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            Text(store.balance(of: card).formatted(locale: locale))
                .font(.rowValue)
                .monospacedDigit()
            Text("Review missing payments or import a statement before correcting the balance.")
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) { balanceActions(card) }.fixedSize()
                VStack(alignment: .leading) { balanceActions(card) }
            }
        }
        .padding()
        .background(Palette.lavender, in: .rect(cornerRadius: Metrics.cardRadius))
    }

    @ViewBuilder private func balanceActions(_ card: Card) -> some View {
        Button("Looks right") { checks = store.recordCheck(card.id, in: checks) }
            .font(.rowTitle)
            .frame(minHeight: Metrics.minTapTarget)
        if !store.checkItems.isEmpty {
            Button("Review payments") { openCheckList() }
                .font(.rowTitle)
                .frame(minHeight: Metrics.minTapTarget)
        }
        Button("Reconcile balance") { sheet = .reconcile(card.id) }
            .font(.rowTitle)
            .frame(minHeight: Metrics.minTapTarget)
    }

    var body: some View {
        @Bindable var router = router

        NavigationStack {
            ScrollView {
                AdaptiveTwoColumn(spacing: Metrics.sectionSpacing) {
                    // The date sits close to the card it dates.
                    VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                        HStack(spacing: 0) {
                            Text(dateLine)
                                .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                                .foregroundStyle(Palette.iron)

                            Button {
                                maskBalances.toggle()
                            } label: {
                                Label {
                                    Text(maskBalances ? "Show Today's amounts" : "Hide Today's amounts")
                                } icon: {
                                    Image.app(maskBalances ? "eye.slash" : "eye")
                                        .font(.subheadline)
                                        .foregroundStyle(Palette.iron)
                                }
                                .labelStyle(.iconOnly)
                                .frame(minWidth: Metrics.minTapTarget, minHeight: Metrics.minTapTarget)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.pressableAction)
                            .accessibilityLabel(maskBalances ? Text("Show Today's amounts") : Text("Hide Today's amounts"))
                            .accessibilityValue(maskBalances ? Text("Hidden") : Text("Visible"))
                        }

                        // Today's card in front, the cards you have behind it (see
                        // `MoneyStore.todayStackSummaries` for when "To spend" joins them).
                        TodayCardStack(
                            cards: store.todayStackSummaries(locale: locale),
                            flows: store.cardCycleFlows,
                            isMasked: maskBalances,
                            stretch: stretch,
                            zoom: zoom,
                            raised: $raisedCard,
                            onNewCard: { sheet = .card(.new) },
                            onEdit: editCard,
                            impact: impact
                        ) {
                            Button {
                                if !isTourShown { sheet = .preview }
                            } label: {
                                TodayCard(
                                    allowance: store.allowance,
                                    currencyCode: store.currencyCode,
                                    daysUntilPayday: store.daysUntilPayday,
                                    isMasked: maskBalances,
                                    flexiblePlan: store.plan.rhythm == .changes
                                )
                            }
                            // Presses like the cards behind it. Never fades: it can't be opened
                            // while amounts are hidden or the tour points at it, but it's still read.
                            .buttonStyle(PressableButtonStyle(pressedScale: Metrics.cardPressedScale, tactileCard: true, dimsWhenDisabled: false))
                            .disabled(maskBalances || isTourShown)
                            .accessibilityHint(Text("What if I spend…"))
                            .matchedTransitionSource(id: ZoomSource.spendingPreview, in: zoom)
                            .tourStop(.todaysMoney)
                        }
                        .tourStop(.cards)
                    }
                    // Spread cards may overhang the next section while pulled; keep them on top.
                    .zIndex(1)
                } trailing: {
                    if let amount = store.paydayIncomeSuggestion, !isTourShown {
                        paydayPrompt(amount)
                    }

                    QuickLogSection(isMasked: maskBalances) { template in
                        sheet = .quickLog(template)
                    }

                    if let summary = store.unseenCycleSummary {
                        CycleSummaryCard(summary: summary, isMasked: maskBalances,
                                         previous: store.archivedCycles.last { $0.end == summary.start },
                                         reviewPlan: { router.selectedTab = .plan }) {
                            withAnimation(.appSmooth) { store.dismissCycleSummary() }
                        }
                        .transition(.opacity)
                    }

                    if store.payments.isEmpty {
                        SetupGuideCard()
                    }

                    BillsDueSection(isMasked: maskBalances) { bill in
                        sheet = .editBill(bill)
                    }

                    // Rate notices come and go as exchange rates arrive. Below the bills,
                    // their arrival can't move a Paid button that's about to be tapped.
                    if store.pendingBillCount > 0 {
                        Label("^[\(store.pendingBillCount) bill](inflect: true) in another currency waiting for a confirmed rate.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.careText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
                    }

                    if store.pendingConversionCount > 0 {
                        Label("^[\(store.pendingConversionCount) payment](inflect: true) in another currency waiting for a confirmed rate.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.careText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
                    }

                    if !maskBalances && !isTourShown && hasFinishedOnboarding {
                        SpendingToolsRow(zoom: zoom, openPreview: { sheet = .preview }, openRecap: { sheet = .recap })
                        if !store.sharing.isActive && !store.isWriteBlocked {
                            Menu("Check my balances") {
                                if !store.checkItems.isEmpty {
                                    Button("Review payments") { openCheckList() }
                                }
                                Button("Import from a bank or another app") { router.sheet = .importFile }
                                Button("Add a payment") { router.presentAdd() }
                                Section("Reconcile balance") {
                                    ForEach(store.activeCards) { card in
                                        Button(card.name) { sheet = .reconcile(card.id) }
                                    }
                                }
                            }
                            .font(.rowTitle)
                            .frame(minHeight: Metrics.minTapTarget)
                        }
                    }

                    TodayPaymentsSection(payments: store.todaysPayments(for: .all), isMasked: maskBalances) { payment in
                        sheet = .editPayment(payment)
                    }

                    if !maskBalances, !isTourShown, hasFinishedOnboarding,
                       router.sheet == nil, store.paydayIncomeSuggestion == nil,
                       let card = store.recoveryCandidate(checks: store.checkDates(checks), setup: setup, later: later) {
                        balanceCheck(for: card)
                    } else if !billsTipDismissed && store.bills.isEmpty && noBillsUntil <= store.now.timeIntervalSince1970 {
                        TipCard { billsTipDismissed = true }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerHorizontalMargins()
                .padding(.bottom, Metrics.sectionSpacing)
            }
            .scrollPosition($scrollPosition)
            .koppiScrollSurface(.dashboard)
            // Pull past the top and the stack fans out, as in Wallet. Only the overscroll
            // is stored, in an object the stack alone reads, so Today's body doesn't rerun.
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                let effective = CardStackLayout.overscrollOffset(offset)
                if abs(stretch.offset - effective) > 0.5 || (effective == 0 && stretch.offset != 0) {
                    stretch.offset = effective
                }
            }
            .onScrollPhaseChange { _, phase in
                stretch.isInteracting = phase == .interacting
                tilt.setScrolling(phase != .idle)
            }
            // Pull down: fresh exchange rates and the shared plan. The system
            // refresh control, not a custom one (see README › Not adopted).
            .refreshable {
                await refresh()
            }
            // Swipe actions on bill and payment rows outside a List (iOS 27+).
            .koppiSwipeActionsContainer()
            .background(Palette.ground)
            // VoiceOver's two-finger double-tap does the screen's main job: add a payment.
            .accessibilityAction(.magicTap, router.presentAdd)
            // "Today" names the back button on Charts; the bar itself shows no title,
            // as on the board: the date line leads the screen instead.
            .navigationTitle("Today")
            .toolbarTitleDisplayMode(.inline)
            .navigationDestination(item: $router.todayDestination) { destination in
                switch destination {
                // Each page grows out of its toolbar button and back into it.
                case .charts:
                    ChartsView()
                        .navigationTransition(.zoom(sourceID: ZoomSource.charts, in: zoom))
                case .settings:
                    // A leading toolbar zoom source can suppress the native Back item.
                    // Use the system push for Settings; Charts retains its trailing zoom.
                    SettingsView()
                }
            }
            .sheet(item: $sheet) { sheet in
                FinanceRevealGate {
                    switch sheet {
                    case .card(let target):
                        CardEditorSheet(card: target.card, defaultCurrency: store.currencyCode) { card in
                            withAnimation(reduceMotion ? .appSmooth : .appCard) { raisedCard = .card(card.id) }
                        }
                        // The editor grows out of the card it edits (or the + Card button).
                        .navigationTransition(.zoom(sourceID: ZoomSource.card(target.id), in: zoom))
                    case .preview:
                        SpendingPreviewSheet()
                            .navigationTransition(.zoom(sourceID: ZoomSource.spendingPreview, in: zoom))
                    case .recap:
                        NavigationStack {
                            FinancialRecapsView()
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button("Done") { self.sheet = nil }
                                    }
                                }
                        }
                        .navigationTransition(.zoom(sourceID: ZoomSource.recap, in: zoom))
                    case .reconcile(let id):
                        AccountReconciliationSheet(cardID: id)
                    case .quickLog(let template):
                        AddPaymentSheet(template: template)
                    case .editBill(let bill):
                        AddBillSheet(editing: bill, nextDue: store.nextEditableDue(for: bill))
                    case .editPayment(let payment):
                        AddPaymentSheet(editing: payment)
                    }
                }
            }
            .toolbar {
                TodayToolbar(
                    zoom: zoom,
                    checkCount: store.checkItems.count,
                    openSettings: router.presentSettings,
                    openCharts: { router.todayDestination = .charts },
                    openCheckList: openCheckList
                )
            }
            .onChange(of: router.tabRetapEvent) { _, event in
                guard event?.tab == .today else { return }
                if router.todayDestination != nil {
                    router.todayDestination = nil
                } else if raisedCard != nil {
                    withAnimation(reduceMotion ? .appSmooth : .appCard) { raisedCard = nil }
                } else {
                    withAnimation(reduceMotion ? nil : .appSmooth) {
                        scrollPosition.scrollTo(edge: .top)
                    }
                }
            }
        }
        .onChange(of: store.todayStackIDs) { _, ids in
            // A raised card that left the stack (deleted, or "To spend" once only one
            // card you live on is left) can't stay raised.
            if let raised = raisedCard, !ids.contains(raised) {
                withAnimation(reduceMotion ? .appSmooth : .appCard) { raisedCard = nil }
            }
        }
        .environment(\.tour, tour)
        .environment(\.deviceTilt, tilt)
        .onAppear { tilt.setRunning(tiltShouldRun) }
        .onChange(of: tiltShouldRun) { _, run in tilt.setRunning(run) }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { visibleFrame = $0 }
        .tourOverlay(tour, isPresented: $isTourShown) { hasSeenTour = true }
        .onChange(of: isTourShown) { _, shown in router.isTouring = shown }
        .onDisappear {
            tilt.setRunning(false)
            dismissTourIfActive()
            cancelReview()
            router.reviewSavedPaymentID = nil
        }
        .onChange(of: router.reviewSavedPaymentID) { _, id in
            guard let id else { return }
            router.reviewSavedPaymentID = nil
            scheduleReview(trigger: .paymentSaved, paymentID: id)
        }
        .onChange(of: router.todayDestination) { _, destination in
            if destination != nil { dismissTourIfActive() }
        }
        .onChange(of: router.selectedTab) { _, tab in
            if tab != .today { dismissTourIfActive() }
        }
        .onChange(of: router.sheet) { _, sheet in
            if sheet != nil {
                dismissTourIfActive()
                cancelReview()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelReview() }
        }

        // Once, after onboarding; again if Settings → Show the tour again resets it.
        // Re-checked after the pause: switching tabs or opening a sheet cancels it.
        .task(id: canOfferTour) {
            guard canOfferTour else { return }
            // Long enough for the number's opening roll and the bars to settle,
            // so the highlights are measured where things finally sit.
            do { try await Task.sleep(for: .milliseconds(1_200)) } catch { return }
            guard canOfferTour, tour.begin(visibleIn: visibleFrame) else { return }
            isTourShown = true
        }
    }

    /// Tilt only while Today is what's on screen: active, its tab, nothing pushed,
    /// no sheet over it, and not with Reduce Motion (Low Power Mode is checked by
    /// `DeviceTilt` itself).
    private var tiltShouldRun: Bool {
        scenePhase == .active
            && !reduceMotion
            && router.selectedTab == .today
            && router.todayDestination == nil
            && router.sheet == nil
            && sheet == nil
            && raisedCard == nil
    }

    /// A payment that just landed on today, while its Undo is offered: the stack
    /// dips the card it came from and shows the amount on it.
    private var impact: StackImpact? {
        guard !maskBalances else { return nil }
        let payment: Payment
        switch store.lastChange {
        case .saved(let saved)?, .quickLogged(let saved)?: payment = saved
        case .deleted?, nil: return nil
        }
        guard payment.kind == .moneyOut, store.calendar.isDate(payment.date, inSameDayAs: store.now) else { return nil }
        return StackImpact(id: payment.id, cardID: payment.cardID, label: "−" + payment.amount.formatted(locale: locale))
    }

    /// Only on Today, with nothing else on screen: a full-screen cover can't
    /// present over a sheet, and the stops must be laid out to be highlighted.
    private var canOfferTour: Bool {
        TourEligibility.resolve(
            seen: hasSeenTour, presenting: isTourShown,
            screenClear: router.sheet == nil && router.selectedTab == .today
                && raisedCard == nil && router.todayDestination == nil && sheet == nil
                && !router.isAddMenuOpen,
            hasStops: tour.hasStops
        ) == .eligible
    }

    private func dismissTourIfActive() {
        if isTourShown {
            isTourShown = false
            tour.end()
        }
        router.isTouring = false
    }

    private func cancelReview() {
        reviewTask?.cancel()
        reviewTask = nil
        reviewState = .blocked
    }

    /// Only a deliberate, successful new save or payday confirmation can enter here.
    private func scheduleReview(trigger: ReviewPromptCoordinator.Trigger, paymentID: UUID) {
        cancelReview()
        guard reviewScreenIsClear else { return }
        let token = UUID()
        reviewState = .scheduled(paymentID: paymentID, token: token)
        let revision = store.revision
        reviewTask = Task { @MainActor in
            defer { reviewState.finish(token: token) }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled, reviewState == .scheduled(paymentID: paymentID, token: token),
                  reviewScreenIsClear, store.revision == revision,
                  store.payments.contains(where: { $0.id == paymentID }) else { return }
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
            let dates = store.payments.filter { $0.addedBy == nil && $0.kind != .move }.map(\.date)
            let coordinator = ReviewPromptCoordinator()
            let now = Date.now
            guard coordinator.isEligible(trigger: trigger, paymentDates: dates,
                    remainingToday: store.allowance.remainingToday,
                    onboardingComplete: hasFinishedOnboarding, isPresenting: false,
                    version: version, now: now, calendar: store.calendar) else { return }
            coordinator.markAsked(version: version, now: now)
            requestReview()
        }
    }

    private var reviewScreenIsClear: Bool {
        guard hasFinishedOnboarding, scenePhase == .active, !store.isWriteBlocked,
              router.selectedTab == .today, router.todayDestination == nil,
              router.sheet == nil, sheet == nil, !isTourShown, !router.isTouring,
              hasSeenTour, store.sharedWelcome == nil else { return false }
        // Includes UIKit/system alerts and SwiftUI presentations not owned by Today.
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
        guard let root = windows.first(where: { $0.isKeyWindow })?.rootViewController else { return false }
        return root.presentedViewController == nil
    }

    private func openCheckList() {
        router.presentCheckList()
    }

    /// The window's zoom namespace when there is one (always, under RootView);
    /// a local one in previews, so the transitions still pair up.
    private var zoom: Namespace.ID {
        rootZoom ?? localZoom
    }

    private func editCard(_ filter: CardFilter) {
        guard case .card(let id) = filter, let card = store.card(id: id) else { return }
        sheet = .card(.edit(card))
    }

    /// "Monday, 30 November". Days to payday moved onto Today's card.
    private var dateLine: String {
        store.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
    }

    /// Pull to refresh: say so if it didn't work, with Try again.
    private func refresh() async {
        let alreadyRefreshingRates = store.isRefreshingExchangeRates
        let ratesUpdated = alreadyRefreshingRates ? true : await store.refreshRates(force: true)
        if SharedPlanService.isFeatureEnabled {
            await store.syncSharedPlan()
        }
        if SharedPlanService.isFeatureEnabled, store.sharing.isActive, store.sharing.lastError != nil {
            store.post(.syncFailed)
        } else if !alreadyRefreshingRates, !ratesUpdated, store.needsRates {
            store.post(.ratesFailed)
        }
    }
}

#Preview {
    TodayView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
}


/// Today's one sheet at a time.
enum TodaySheet: Identifiable {
    /// A card's editor, or a new card's.
    case card(CardEditorTarget)
    case reconcile(Card.ID)
    case preview, recap
    /// Add, filled in from a Log again pill (its long-press → Edit amount).
    case quickLog(Payment)
    /// Editing a bill from Due before payday.
    case editBill(Bill)
    /// Editing a payment from Today's payments.
    case editPayment(Payment)

    var id: String {
        switch self {
        case .card(let target): "card.\(target.id)"
        case .preview: "preview"
        case .recap: "recap"
        case .reconcile(let id): "reconcile.\(id)"
        case .quickLog(let template): "quickLog.\(template.id)"
        case .editBill(let bill): "bill.\(bill.id)"
        case .editPayment(let payment): "payment.\(payment.id)"
        }
    }
}
