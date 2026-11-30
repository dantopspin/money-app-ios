import SwiftUI
import TipKit

/// "How much can I spend today?"
struct TodayView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    /// The card raised in the stack, if any.
    @State private var raisedCard: CardFilter?
    @State private var editingCard: CardEditorTarget?
    @State private var isChartsShown = false
    @State private var tour = TourModel()
    @State private var isTourShown = false
    @State private var visibleFrame: CGRect = .zero
    @AppStorage("hasSeenTour") private var hasSeenTour = false

    var body: some View {
        NavigationStack {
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
                    .padding(.horizontal, 20)

                    TodayCardStack(
                        cards: store.cardSummaries,
                        raised: $raisedCard,
                        onNewCard: { editingCard = .new },
                        onEdit: editCard
                    )
                    .padding(.horizontal, 16)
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

                    TodayPaymentsSection(payments: store.todaysPayments(for: .all))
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
            .background(Palette.bone)
            // VoiceOver's two-finger double-tap does the screen's main job: add a payment.
            .accessibilityAction(.magicTap, router.presentAdd)
            // "Today" names the back button on Charts; the bar itself shows no title,
            // as on the board: the date line leads the screen instead.
            .navigationTitle("Today")
            .toolbarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $isChartsShown) {
                ChartsView()
            }
            .sheet(item: $editingCard) { target in
                CardEditorSheet(card: target.card, defaultCurrency: store.currencyCode) { card in
                    withAnimation(.appCard) { raisedCard = .card(card.id) }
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
        #if DEBUG
        .overlay(alignment: .topLeading) {
            if UserDefaults.standard.bool(forKey: "debugTourFrames") {
                TourFrameProbe(tour: tour, screen: visibleFrame)
            }
        }
        #endif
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

    /// Only on Today, with nothing else on screen: a full-screen cover can't
    /// present over a sheet, and the stops must be laid out to be highlighted.
    private var canOfferTour: Bool {
        !hasSeenTour
            && !isTourShown
            && router.sheet == nil
            && router.selectedTab == .today
            && raisedCard == nil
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

#if DEBUG
/// CI screenshots only (`-debugTourFrames YES`): outlines each tour stop where the
/// tour thinks it is, in red, with the numbers, so a misplaced highlight can be seen.
private struct TourFrameProbe: View {
    let tour: TourModel
    let screen: CGRect
    @State private var tick = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(tour.debugFrames.keys.sorted()), id: \.self) { order in
                if let frame = tour.debugFrames[order] {
                    Rectangle()
                        .stroke(Color.red, lineWidth: 2) // design-lint: ignore (debug probe)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX - screen.minX, y: frame.minY - screen.minY)
                }
            }
            Text(verbatim: "screen \(Int(screen.minY)) h\(Int(screen.height)) · " + tour.debugFrames.keys.sorted().map { "\($0):\(Int(tour.debugFrames[$0]?.minY ?? -1))" }.joined(separator: " ") + " · \(tick)")
                .font(.caption2)
                .foregroundStyle(Color.red) // design-lint: ignore (debug probe)
                .background(Color.white) // design-lint: ignore (debug probe)
                .offset(y: 300)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                tick += 1
            }
        }
    }
}
#endif
