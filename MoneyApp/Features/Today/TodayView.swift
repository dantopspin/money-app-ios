import SwiftUI
import TipKit

/// "How much can I spend today?"
struct TodayView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The card raised in the stack, if any.
    @State private var raisedCard: CardFilter?
    @State private var editingCard: CardEditorTarget?
    /// How far the page is pulled down past its top; only the card stack reads it.
    @State private var stretch = StackStretch()
    /// Flips only when the hero crosses the top threshold, so scrolling doesn't rerun body.
    @State private var isHeroCollapsed = false
    @Environment(\.zoomNamespace) private var rootZoom
    @Namespace private var localZoom
    @State private var tour = TourModel()
    @State private var isTourShown = false
    @State private var visibleFrame: CGRect = .zero
    @AppStorage("hasSeenTour") private var hasSeenTour = false

    private static let topAnchorID = "todayTop"

    var body: some View {
        @Bindable var router = router

        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: Metrics.sectionSpacing) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(dateLine)
                                .font(.medeo(15, weight: .medium, relativeTo: .subheadline))
                                .foregroundStyle(Palette.iron)
                            VStack(alignment: .leading, spacing: 10) {
                                TodayAmountView(allowance: store.allowance, currencyCode: store.currencyCode)
                                AllowanceCaption(allowance: store.allowance, currencyCode: store.currencyCode, daysUntilPayday: store.daysUntilPayday)
                            }
                            .tourStop(.todaysMoney)
                        }
                        .id(Self.topAnchorID)
                        .padding(.horizontal, 20)
                        .scrollTransition(.interactive, axis: .vertical) { content, phase in
                            content
                                .opacity(phase.value < 0 ? max(0, 1 + phase.value * 1.4) : 1)
                                .scaleEffect(reduceMotion || phase.value >= 0 ? 1 : max(0.94, 1 + phase.value * 0.06), anchor: .topLeading)
                        }

                        TodayCardStack(
                            cards: store.cardSummaries,
                            stretch: stretch,
                            zoom: zoom,
                            raised: $raisedCard,
                            onNewCard: { editingCard = .new },
                            onEdit: editCard
                        )
                        .padding(.horizontal, 16)
                        // Spread cards may overhang the next section while pulled; keep them on top.
                        .zIndex(1)
                        .tourStop(.cards)

                        if let failure = store.loadFailure {
                            DataRecoveryCard(failure: failure) {
                                withAnimation(.appSmooth) { store.clearLoadFailure() }
                            }
                            .padding(.horizontal)
                            .transition(.opacity)
                        }

                        if let summary = store.unseenCycleSummary {
                            CycleSummaryCard(summary: summary) {
                                withAnimation(.appSmooth) { store.dismissCycleSummary() }
                            }
                            .padding(.horizontal)
                            .transition(.opacity)
                        }

                        if store.pendingBillCount > 0 {
                            Label("^[\(store.pendingBillCount) bill](inflect: true) in another currency will count once today's rates load.", systemImage: "arrow.triangle.2.circlepath")
                                .font(.rowDetail)
                                .foregroundStyle(Palette.careText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                                .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
                                .padding(.horizontal)
                        }

                        if store.pendingConversionCount > 0 {
                            Label("^[\(store.pendingConversionCount) payment](inflect: true) in another currency will count once today's rates load.", systemImage: "arrow.triangle.2.circlepath")
                                .font(.rowDetail)
                                .foregroundStyle(Palette.careText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                                .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
                                .padding(.horizontal)
                        }

                        if store.payments.isEmpty {
                            SetupGuideCard()
                                .padding(.horizontal)
                        }

                        BillsComingUpSection(bills: store.upcomingBills)
                            .padding(.horizontal)

                        TodayPaymentsSection(payments: store.todaysPayments(for: .all))
                            .padding(.horizontal)

                        TipCard()
                            .padding(.horizontal)
                    }
                    .padding(.bottom, Metrics.sectionSpacing)
                }
                .softTopEdge()
                // Pull past the top and the stack fans out, as in Wallet. Only the overscroll
                // is stored, in an object the stack alone reads, so Today's body doesn't rerun.
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
                } action: { _, pulled in
                    stretch.pulled = pulled
                }
                // Hysteresis band (96...116 pt) prevents pill flicker without rerunning body per pixel.
                .onScrollGeometryChange(for: ScrollZone.self) { geometry in
                    let scrolled = geometry.contentOffset.y + geometry.contentInsets.top
                    if scrolled > 116 { return .collapsed }
                    if scrolled < 96 { return .top }
                    return .middle
                } action: { _, zone in
                    switch zone {
                    case .collapsed where !isHeroCollapsed:
                        isHeroCollapsed = true
                    case .top where isHeroCollapsed:
                        isHeroCollapsed = false
                    default:
                        break
                    }
                }
                // Pull down: fresh exchange rates and the shared plan. The system
                // refresh control, not a custom one (see README › Not adopted).
                .refreshable {
                    await refresh()
                }
                // Swipe actions on bill and payment rows outside a List (iOS 27).
                .swipeActionsContainer()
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
                        SettingsView()
                            .navigationTransition(.zoom(sourceID: ZoomSource.settings, in: zoom))
                    }
                }
                .sheet(item: $editingCard) { target in
                    CardEditorSheet(card: target.card, defaultCurrency: store.currencyCode) { card in
                        withAnimation(.appCard) { raisedCard = .card(card.id) }
                    }
                    // The editor grows out of the card it edits (or the + Card button).
                    .navigationTransition(.zoom(sourceID: ZoomSource.card(target.id), in: zoom))
                }
                .toolbar {
                    TodayToolbar(
                        zoom: zoom,
                        checkCount: store.checkItems.count,
                        allowance: store.allowance,
                        currencyCode: store.currencyCode,
                        showsCompactAllowance: isHeroCollapsed,
                        scrollToTop: {
                            withAnimation(reduceMotion ? nil : .appSmooth) {
                                proxy.scrollTo(Self.topAnchorID, anchor: .top)
                            }
                        },
                        openSettings: router.presentSettings,
                        openCharts: { router.todayDestination = .charts },
                        openCheckList: openCheckList
                    )
                }
            }
        }
        .environment(\.tour, tour)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { visibleFrame = $0 }
        .tourOverlay(tour, isPresented: $isTourShown) { hasSeenTour = true }
        .onChange(of: isTourShown) { _, shown in router.isTouring = shown }
        .onDisappear { router.isTouring = false }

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

    private enum ScrollZone: Equatable {
        case top, middle, collapsed
    }

    /// Only on Today, with nothing else on screen: a full-screen cover can't
    /// present over a sheet, and the stops must be laid out to be highlighted.
    private var canOfferTour: Bool {
        !hasSeenTour
            && !isTourShown
            && router.sheet == nil
            && router.selectedTab == .today
            && raisedCard == nil
            && router.todayDestination == nil
            && editingCard == nil
            && tour.hasStops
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
        editingCard = .edit(card)
    }

    /// "Monday, 30 November · 13 days to payday": the date and the one fact the number depends on.
    private var dateLine: String {
        let date = store.now.formatted(.dateTime.weekday(.wide).day().month(.wide))
        switch store.daysUntilPayday {
        case ...0: return String(localized: "\(date) · Payday today")
        case 1: return String(localized: "\(date) · Payday tomorrow")
        default: return String(localized: "\(date) · \(store.daysUntilPayday) days to payday")
        }
    }

    /// Pull to refresh: say so if it didn't work, with Try again.
    private func refresh() async {
        let ratesUpdated = await store.refreshRates(force: true)
        await store.syncSharedPlan()
        if store.sharing.isActive, store.sharing.lastError != nil {
            store.post(.syncFailed)
        } else if !ratesUpdated, store.needsRates {
            store.post(.ratesFailed)
        }
    }
}

#Preview {
    TodayView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
}
