import SwiftUI
import Testing
import UIKit
@testable import MoneyApp

/// Draws real screens in a window and looks at them, for what unit tests can't see:
/// a card that lost its face, a page with no way back.
@MainActor
@Suite(.serialized)
struct ScreenRenderingTests {
    /// A window over the app's own, gone when the test is.
    func show(_ view: some View, _ body: (UIWindow) async throws -> Void) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .light
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        try await body(window)
    }

    func until(_ seconds: Double = 6, _ condition: () -> Bool) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    /// 0 black, 1 white.
    func brightness(of window: UIWindow, at point: CGPoint) -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
            window.drawHierarchy(in: CGRect(origin: CGPoint(x: -point.x, y: -point.y), size: window.bounds.size), afterScreenUpdates: true)
        }
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let cgImage = image.cgImage,
              let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return -1 }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(pixel[0]) + Double(pixel[1]) + Double(pixel[2])) / 765
    }

    struct Stack: View {
        let cards: [CardSummary]
        @Namespace private var zoom
        @State private var raised: CardFilter?

        var body: some View {
            TodayCardStack(cards: cards, stretch: StackStretch(), zoom: zoom, raised: $raised, onNewCard: {}, onEdit: { _ in })
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(16)
                .background(.white)
                .ignoresSafeArea()
        }
    }

    /// Under the header (44 + 12 + 16), halfway down a card's visible strip, placed by
    /// the stack's own layout (default text size: 196 pt cards, 56 pt strips).
    func cardLight(_ index: Int, in window: UIWindow) -> Double {
        let top = CardStackLayout.restTop(index: index, hasAggregate: true, height: 196, peek: 56, spread: 0)
        return brightness(of: window, at: CGPoint(x: window.bounds.midX, y: 72 + top + 28))
    }

    /// The ink face is dark; the white page behind a missing card is not.
    static func hasFace(_ light: Double) -> Bool { light >= 0 && light < 0.4 }

    @Test("Every card keeps its face, after onboarding and without it", arguments: [true, false])
    func cardsKeepTheirFaces(arriving: Bool) async throws {
        let router = AppRouter()
        router.isArrivingFromOnboarding = arriving
        let tints: [Card.Tint] = [.ink, .ink, .ink, .ink]
        let cards = tints.enumerated().map { index, tint in
            CardSummary(id: index == 0 ? .all : .card(UUID()), name: "Card", balance: Money(minorUnits: 100, currencyCode: "GBP"), tint: tint, lastFour: nil, caption: nil)
        }
        try await show(Stack(cards: cards).environment(router).environment(MoneyStore.sample()).environment(PurchaseManager())) { window in
            // Wait on what the test is about, not on a guess at how long it takes. A fixed
            // pause failed once on a starved CI runner: the arrival hadn't begun when it
            // ended, so every card was still at its first, invisible keyframe.
            // First the arrival has to have been taken up (cards have faces before it starts,
            // so without this the test could pass without playing it), then every card has
            // to settle with a face. The waits end as soon as that's true; the limits only
            // bound a failure.
            let start = ContinuousClock.now
            if arriving {
                let started = try await until { !router.isArrivingFromOnboarding }
                #expect(started, "The arrival never started")
            }
            _ = try await until(10) { cards.indices.allSatisfy { Self.hasFace(cardLight($0, in: window)) } }
            let waited = ContinuousClock.now - start
            let state = window.windowScene?.activationState == .foregroundActive ? "active" : "not active"
            for index in cards.indices {
                let value = cardLight(index, in: window)
                #expect(Self.hasFace(value), "Card \(index) has no face: \(value), after \(waited), scene \(state)")
            }
        }
    }

    struct Today: View {
        let router: AppRouter
        @Namespace private var zoom

        var body: some View {
            TodayView()
                .environment(MoneyStore.sample())
                .environment(router)
                .environment(PurchaseManager())
                .environment(\.zoomNamespace, zoom)
        }
    }

    /// Back's chevron, as drawn: something dark where the bar's leading button goes.
    func hasBackButton(in window: UIWindow) -> Bool {
        var darkest = 1.0
        for x in stride(from: 28.0, through: 48, by: 1) {
            darkest = min(darkest, brightness(of: window, at: CGPoint(x: x, y: window.safeAreaInsets.top + 22)))
        }
        return darkest < 0.4
    }

    @Test("Settings and Charts opened from Today have a Back button", arguments: [TodayDestination.settings, .charts])
    func pagesHaveBack(destination: TodayDestination) async throws {
        UserDefaults.standard.set(true, forKey: "hasSeenTour")
        let router = AppRouter()
        try await show(Today(router: router)) { window in
            try await Task.sleep(for: .seconds(1.5))
            router.todayDestination = destination
            // Let the push transition complete so `hasBackButton` measures the destination's
            // Back chevron rather than Today's outgoing leading Settings icon.
            try await Task.sleep(for: .milliseconds(700))
            _ = try await until(10) { hasBackButton(in: window) }
            #expect(hasBackButton(in: window), "\(destination) has no way back")
        }
    }

    @Test("A card's turn to rise never makes it vanish", arguments: [true, false])
    func assemblyStaysFinite(reduceMotion: Bool) {
        for index in 0..<20 {
            #expect(StackAssembly.wait(index: index) > 0)
            let timeline = KeyframeTimeline(initialValue: StackAssembly.Values()) {
                StackAssembly.keyframes(index: index, reduceMotion: reduceMotion)
            }
            for step in 0...100 {
                let value = timeline.value(time: timeline.duration * Double(step) / 100)
                #expect(value.y.isFinite && value.opacity.isFinite)
            }
            let end = timeline.value(time: timeline.duration)
            // A spring's last few points settle after its keyframe ends.
            #expect(abs(end.y) < 12)
            #expect(abs(end.opacity - 1) < 0.01)
        }
    }

    @Test("Words on obsidian, and on the button on it, clear 4.5:1 in both modes")
    func obsidianTextIsReadable() {
        for trait in ContrastTests.traits {
            #expect(ContrastTests.ratio(Palette.onObsidian, on: Palette.obsidian, in: trait.value) >= 4.5)
            #expect(ContrastTests.ratio(Palette.onObsidianFill, on: Palette.onObsidian, in: trait.value) >= 4.5)
        }
    }

    private func allScrollViews(in root: UIView) -> [UIScrollView] {
        var result: [UIScrollView] = []
        if let sv = root as? UIScrollView { result.append(sv) }
        for child in root.subviews {
            result.append(contentsOf: allScrollViews(in: child))
        }
        return result
    }

    /// Finds the visible UICollectionView (SwiftUI List) in the window hierarchy,
    /// optionally matching an explicit accessibilityIdentifier so underlying tab Lists are never picked.
    private func frontmostCollectionView(in window: UIWindow, identifier: String? = nil) -> UICollectionView? {
        let visible = allScrollViews(in: window)
            .compactMap { $0 as? UICollectionView }
            .filter { cv in
                !cv.isHidden && cv.alpha > 0.01 && cv.bounds.height > 200
            }
        if let identifier, let matched = visible.last(where: { $0.accessibilityIdentifier == identifier }) {
            return matched
        }
        // Fallback: pick the UICollectionView belonging to the frontmost UINavigationController.topViewController.
        func topNavViews(from vc: UIViewController?) -> [UIView] {
            guard let vc else { return [] }
            if let tab = vc as? UITabBarController {
                return topNavViews(from: tab.selectedViewController)
            }
            if let nav = vc as? UINavigationController, let top = nav.topViewController?.view {
                return [top]
            }
            return vc.children.flatMap { topNavViews(from: $0) }
        }
        for topView in topNavViews(from: window.rootViewController).reversed() {
            if let cv = allScrollViews(in: topView).compactMap({ $0 as? UICollectionView }).last(where: { !$0.isHidden && $0.bounds.height > 200 }) {
                return cv
            }
        }
        return visible.last
    }

    private struct MainShell: View {
        let store: MoneyStore
        let router: AppRouter
        @Namespace private var zoom

        var body: some View {
            MainTabView()
                .environment(store)
                .environment(router)
                .environment(PurchaseManager())
                .environment(\.zoomNamespace, zoom)
        }
    }

    @Test("Every tab viewport extends behind the floating navigation bar",
          arguments: [AppTab.today, .history, .plan])
    func tabViewportClearance(tab: AppTab) async throws {
        UserDefaults.standard.set(true, forKey: "hasSeenTour")
        LayoutGeometryProbe.reset()
        let router = AppRouter()
        router.selectedTab = tab
        try await show(MainShell(store: MoneyStore.sample(), router: router)) { _ in
            let measured = try await until(6) {
                LayoutGeometryProbe.appTabBarFrame.height > 0 &&
                LayoutGeometryProbe.tabViewportFrame.height > 0
            }
            #expect(measured, "The actual tab viewport and bar must both be measured")
            let viewport = LayoutGeometryProbe.tabViewportFrame
            let bar = LayoutGeometryProbe.appTabBarFrame
            #expect(viewport.height > 0)
            #expect(bar.height > 0)
            #expect(viewport.maxY >= bar.maxY - 1, "The viewport must extend behind the full bar, not clip above it")
        }
    }

    @Test("ChartsView and pushed Lists settle with bottom content strictly above AppTabBar")
    func chartsAndPushedListBottomClearance() async throws {
        UserDefaults.standard.set(true, forKey: "hasSeenTour")
        LayoutGeometryProbe.reset()
        let store = MoneyStore.sample()
        let router = AppRouter()

        @MainActor
        func scrollListToBottomAndSettle(_ collectionView: UICollectionView) async throws {
            // Scroll until lazy SwiftUI List sections finish materializing and contentOffset converges to bottom.
            for _ in 0..<6 {
                collectionView.layoutIfNeeded()
                let maxOffsetY = max(
                    -collectionView.adjustedContentInset.top,
                    collectionView.contentSize.height - collectionView.bounds.height + collectionView.adjustedContentInset.bottom
                )
                if abs(collectionView.contentOffset.y - maxOffsetY) < 1 && maxOffsetY > 0 {
                    break
                }
                collectionView.setContentOffset(CGPoint(x: 0, y: maxOffsetY), animated: false)
                collectionView.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(300))
            }
        }

        try await show(MainShell(store: store, router: router)) { window in
            _ = try await until(6) { LayoutGeometryProbe.appTabBarFrame.height > 0 }
            let actualTabBarMinY = LayoutGeometryProbe.appTabBarFrame.minY
            #expect(actualTabBarMinY > 0, "Failed to measure actual AppTabBar frame")

            // 1. Open ChartsView via Today's zoom route.
            LayoutGeometryProbe.chartsFinalCardFrame = .zero
            router.todayDestination = .charts
            _ = try await until(6) { hasBackButton(in: window) }
            try await Task.sleep(for: .milliseconds(500))
            let chartsList = try #require(frontmostCollectionView(in: window, identifier: "charts.list"))
            try await scrollListToBottomAndSettle(chartsList)
            _ = try await until(3) { LayoutGeometryProbe.chartsFinalCardFrame.maxY > 0 }
            let todayChartsMaxY = LayoutGeometryProbe.chartsFinalCardFrame.maxY
            print("GEOMETRY Charts(Today): actualTabBarMinY=\(actualTabBarMinY), actualFinalCardMaxY=\(todayChartsMaxY)")
            #expect(todayChartsMaxY > 0, "ChartsView Highlights card frame was not measured")
            #expect(todayChartsMaxY < actualTabBarMinY, "Charts(Today) final card (\(todayChartsMaxY)) overlapped AppTabBar (\(actualTabBarMinY))")

            // 2. Open ChartsView via History's zoom route in a clean shell (never silently skipped).
            let historyRouter = AppRouter()
            historyRouter.selectedTab = .history
            LayoutGeometryProbe.reset()
            try await show(MainShell(store: store, router: historyRouter)) { histWindow in
                _ = try await until(6) {
                    LayoutGeometryProbe.appTabBarFrame.height > 0 &&
                    frontmostCollectionView(in: histWindow) != nil
                }
                let histTabBarMinY = LayoutGeometryProbe.appTabBarFrame.minY
                let historyRootCVs = Set(allScrollViews(in: histWindow).compactMap { $0 as? UICollectionView }.map(ObjectIdentifier.init))
                #expect(!historyRootCVs.isEmpty, "HistoryView root List was not found")

                historyRouter.historyDestination = .charts
                _ = try await until(6) {
                    hasBackButton(in: histWindow) &&
                    allScrollViews(in: histWindow)
                        .compactMap { $0 as? UICollectionView }
                        .contains { !historyRootCVs.contains(ObjectIdentifier($0)) && !$0.isHidden && $0.bounds.height > 200 }
                }
                try await Task.sleep(for: .milliseconds(600))
                let histChartsList = try #require(
                    allScrollViews(in: histWindow)
                        .compactMap { $0 as? UICollectionView }
                        .last { !historyRootCVs.contains(ObjectIdentifier($0)) && !$0.isHidden && $0.bounds.height > 200 }
                )
                try await scrollListToBottomAndSettle(histChartsList)
                _ = try await until(3) { LayoutGeometryProbe.chartsFinalCardFrame.maxY > 0 }
                let historyChartsMaxY = LayoutGeometryProbe.chartsFinalCardFrame.maxY
                print("GEOMETRY Charts(History): actualTabBarMinY=\(histTabBarMinY), actualFinalCardMaxY=\(historyChartsMaxY), offsetY=\(histChartsList.contentOffset.y), contentH=\(histChartsList.contentSize.height), bottomInset=\(histChartsList.adjustedContentInset.bottom)")
                #expect(historyChartsMaxY > 0, "History ChartsView Highlights card frame was not measured")
                #expect(historyChartsMaxY < histTabBarMinY, "Charts(History) final card (\(historyChartsMaxY)) overlapped AppTabBar (\(histTabBarMinY))")
            }

            // 3. Push a List destination (DebtsView) and measure actual final content cell maxY vs actual AppTabBar minY.
            struct PushedDebtsHost: View {
                let store: MoneyStore
                let router: AppRouter
                @State private var path: [PlanDestination] = [.debts]
                @State private var barHeight: CGFloat = 54
                var body: some View {
                    NavigationStack(path: $path) {
                        Color.clear
                            .navigationDestination(for: PlanDestination.self) { dest in
                                if dest == .debts { DebtsView() }
                            }
                    }
                    .environment(store)
                    .environment(router)
                    .environment(\.tabBarClearance, barHeight + Metrics.rowSpacing)
                    .overlay(alignment: .bottom) {
                        AppTabBar(selection: .constant(.plan), onCapture: { _ in }, saves: 0, entranceSettled: true)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                                barHeight = frame.height
                                LayoutGeometryProbe.appTabBarFrame = frame
                            }
                    }
                }
            }
            LayoutGeometryProbe.appTabBarFrame = .zero
            try await show(PushedDebtsHost(store: store, router: router)) { debtsWindow in
                _ = try await until(6) { LayoutGeometryProbe.appTabBarFrame.height > 0 }
                let debtsTabBarMinY = LayoutGeometryProbe.appTabBarFrame.minY
                let debtsList = try #require(frontmostCollectionView(in: debtsWindow))
                try await scrollListToBottomAndSettle(debtsList)
                let lastContentSection = max(0, debtsList.numberOfSections - 2)
                let contentCells = debtsList.visibleCells.filter { cell in
                    guard let indexPath = debtsList.indexPath(for: cell) else { return false }
                    return indexPath.section <= lastContentSection
                }
                let lastCell = try #require(contentCells.max(by: {
                    $0.convert($0.bounds, to: debtsWindow).maxY < $1.convert($1.bounds, to: debtsWindow).maxY
                }))
                let debtsLastMaxY = lastCell.convert(lastCell.bounds, to: debtsWindow).maxY
                print("GEOMETRY PushedList(Debts): actualTabBarMinY=\(debtsTabBarMinY), actualFinalCellMaxY=\(debtsLastMaxY)")
                #expect(debtsLastMaxY < debtsTabBarMinY, "Pushed DebtsView final cell (\(debtsLastMaxY)) overlapped AppTabBar (\(debtsTabBarMinY))")
            }
        }
    }

    @Test("Words on every card colour clear 4.5:1", arguments: [Card.Tint.violet, .ink, .lavender, .bone, .mint, .ocean, .sun, .berry])
    func cardTextIsReadable(tint: Card.Tint) {
        for trait in ContrastTests.traits {
            let ratio = ContrastTests.ratio(tint.foreground, on: tint.background, in: trait.value)
            #expect(ratio >= 4.5, "\(tint) in \(trait.name): \(ContrastTests.rounded(ratio))")
        }
    }

    @Test("KoppiScrollSurface policy enforces coherent clearance, edge effects, and bounce contracts")
    func scrollSurfacePolicyContract() {
        #expect(KoppiScrollSurface.dashboard.appliesBottomSoftEdge)
        #expect(KoppiScrollSurface.dashboard.appliesContentTabBarClearance)
        #expect(KoppiScrollSurface.dashboard.appliesIndicatorTabBarClearance)
        #expect(!KoppiScrollSurface.dashboard.usesContentSizedBounce)

        // Collection lists behind AppTabBar rely on TabBarPushedListClearance for content
        // across UIKit zoom/push transitions and reserve indicator clearance + soft bottom edge.
        #expect(KoppiScrollSurface.collectionList.appliesBottomSoftEdge)
        #expect(!KoppiScrollSurface.collectionList.appliesContentTabBarClearance)
        #expect(KoppiScrollSurface.collectionList.appliesIndicatorTabBarClearance)
        #expect(!KoppiScrollSurface.collectionList.usesContentSizedBounce)

        // Detail lists (Settings) and modal forms do not reserve floating tab-bar clearance.
        #expect(!KoppiScrollSurface.detailList.appliesBottomSoftEdge)
        #expect(!KoppiScrollSurface.detailList.appliesContentTabBarClearance)
        #expect(!KoppiScrollSurface.detailList.appliesIndicatorTabBarClearance)

        #expect(!KoppiScrollSurface.modalForm().appliesBottomSoftEdge)
        #expect(!KoppiScrollSurface.modalForm().appliesContentTabBarClearance)
        #expect(!KoppiScrollSurface.modalForm().appliesIndicatorTabBarClearance)
        #expect(!KoppiScrollSurface.modalForm(bounceBasedOnSize: false).usesContentSizedBounce)
        #expect(KoppiScrollSurface.modalForm(bounceBasedOnSize: true).usesContentSizedBounce)
    }
}
