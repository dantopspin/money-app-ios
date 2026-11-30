import SwiftUI
import TipKit

/// "How much can I spend today?"
struct TodayView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @State private var cardFilter: CardFilter? = .all
    @State private var editingCard: CardEditorTarget?
    @State private var wallet: WalletRoute?
    @State private var isChartsShown = false
    @State private var tour = TourModel()
    @State private var isTourShown = false
    @State private var visibleFrame: CGRect = .zero
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @Namespace private var walletZoom

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Metrics.sectionSpacing) {
                    VStack(spacing: 16) {
                        SpendRingView(allowance: store.allowance, currencyCode: store.currencyCode)
                            .tourStop(.todaysMoney)
                        AllowanceCaption(allowance: store.allowance, currencyCode: store.currencyCode, daysUntilPayday: store.daysUntilPayday)
                    }
                    .padding(.top, 8)

                    CardCarousel(
                        cards: store.cardSummaries,
                        selection: $cardFilter,
                        onNewCard: { editingCard = .new },
                        onEdit: editCard,
                        onOpen: { wallet = WalletRoute(filter: $0) },
                        zoomNamespace: walletZoom
                    )
                    .tourStop(.cards)

                    if store.pendingConversionCount > 0 {
                        Label("^[\(store.pendingConversionCount) payment](inflect: true) in another currency will count once today's rates load.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.careText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(Palette.bone, in: .rect(cornerRadius: Metrics.cardRadius))
                            .padding(.horizontal)
                    }

                    if store.payments.isEmpty {
                        SetupGuideCard()
                            .padding(.horizontal)
                    }

                    BillsComingUpSection(bills: store.upcomingBills)
                        .padding(.horizontal)

                    TodayPaymentsSection(payments: store.todaysPayments(for: cardFilter ?? .all))
                        .padding(.horizontal)

                    TipCard()
                        .padding(.horizontal)
                }
                .padding(.bottom, Metrics.sectionSpacing)
            }
            .softTopEdge()
            // Pull down: fresh exchange rates and the shared plan. The system
            // refresh control, not a custom one (see README › Not adopted).
            .refreshable {
                await refresh()
            }
            // Swipe actions on bill and payment rows outside a List (iOS 27).
            .swipeActionsContainer()
            .background(Palette.paper)
            // VoiceOver's two-finger double-tap does the screen's main job: add a payment.
            .accessibilityAction(.magicTap, router.presentAdd)
            .navigationTitle(Text(store.now, format: .dateTime.weekday(.wide).day().month(.wide)))
            // The one fact the number depends on, under the date.
            .navigationSubtitle(paydaySubtitle)
            .navigationDestination(isPresented: $isChartsShown) {
                ChartsView()
            }
            .navigationDestination(item: $wallet) { route in
                WalletView(selection: route.cardID)
                    .navigationTransition(.zoom(sourceID: route.source, in: walletZoom))
            }
            .sheet(item: $editingCard) { target in
                CardEditorSheet(card: target.card, defaultCurrency: store.currencyCode) { card in
                    withAnimation(.appCard) { cardFilter = .card(card.id) }
                }
            }
            .toolbar {
                TodayToolbar(
                    checkCount: store.checkItems.count,
                    openSettings: router.presentSettings,
                    openCharts: { isChartsShown = true },
                    openCheckList: openCheckList
                )
            }
        }
        .environment(\.tour, tour)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { visibleFrame = $0 }
        .tourOverlay(tour, isPresented: $isTourShown) { hasSeenTour = true }
        // Once, after onboarding; again if Settings → Show the tour again resets it.
        // Re-checked after the pause: switching tabs or opening a sheet cancels it.
        .task(id: canOfferTour) {
            guard canOfferTour else { return }
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            guard canOfferTour, tour.begin(visibleIn: visibleFrame) else { return }
            isTourShown = true
        }
    }

    /// Only on Today, with nothing else on screen: a full-screen cover can't
    /// present over a sheet, and the stops must be laid out to be highlighted.
    private var canOfferTour: Bool {
        !hasSeenTour
            && !isTourShown
            && router.sheet == nil
            && router.selectedTab == .today
            && wallet == nil
            && !isChartsShown
            && editingCard == nil
            && tour.hasStops
    }

    private func openCheckList() {
        router.presentCheckList()
    }

    private func editCard(_ filter: CardFilter) {
        guard case .card(let id) = filter, let card = store.card(id: id) else { return }
        editingCard = .edit(card)
    }

    private var paydaySubtitle: Text {
        switch store.daysUntilPayday {
        case ...0: Text("Payday today")
        case 1: Text("Payday tomorrow")
        default: Text("^[\(store.daysUntilPayday) day](inflect: true) to payday")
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
