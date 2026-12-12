import SwiftUI

/// Today, History and Plan, with the design boards' bottom bar (AppTabBar): a glass
/// pill of tabs and a separate violet + whose menu grows up out of it. TabView keeps
/// each tab's state; its own bar is hidden. Undo and notices sit just above the bar.
struct MainTabView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entranceSettled = false
    /// +1 per new payment saved; the + acknowledges each one. Only goes up, so the
    /// Undo window closing later doesn't bounce it again.
    @State private var saveCount = 0
    /// The floating bar's measured height; seed the standard compact size.
    @State private var barHeight: CGFloat = 54

    var body: some View {
        @Bindable var router = router

        // The bar floats over the full tab viewport. Only scroll content/indicator
        // clearance reserves its measured height; no clipping or viewport shortening.
        TabView(selection: $router.selectedTab) {
            Tab(value: AppTab.today) {
                TodayView().toolbarVisibility(.hidden, for: .tabBar)
            }
            Tab(value: AppTab.history) {
                HistoryView().toolbarVisibility(.hidden, for: .tabBar)
            }
            Tab(value: AppTab.plan) {
                PlanView().toolbarVisibility(.hidden, for: .tabBar)
            }
        }
        // Only the viewport suppresses tab-switch animation. The floating bar is
        // attached outside this modifier and retains its local selection spring.
        .transaction(value: router.selectedTab) { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            #if DEBUG
            LayoutGeometryProbe.tabViewportFrame = frame
            #endif
        }
        .environment(\.tabBarClearance, clearance)
        .overlay(alignment: .bottom) {
            // Settings is a full page: no tab bar under it, and zero dead bottom space.
            if !isSettingsShown {
                AppTabBar(
                    selection: $router.selectedTab,
                    onCapture: { mode in
                        store.clearUndo()
                        switch mode {
                        case .type: router.presentAdd()
                        case .say: router.presentVoice()
                        case .snap: router.presentSnap()
                        }
                    },
                    saves: saveCount,
                    entranceSettled: entranceSettled,
                    onRetap: { router.handleTabTap($0) }
                )
                .readableContentWidth(460)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                // Under the tour's dimmer: the tour is modal, so the bar can't be used.
                .opacity(router.isTouring ? 0.3 : 1)
                .allowsHitTesting(!router.isTouring)
                .accessibilityHidden(router.isTouring)
                .animation(reduceMotion ? nil : .appSmooth, value: router.isTouring)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    if abs(barHeight - frame.height) > 0.5 { barHeight = frame.height }
                    #if DEBUG
                    LayoutGeometryProbe.appTabBarFrame = frame
                    #endif
                }
            }
        }
        .background(Palette.ground)
        .overlay(alignment: .bottom) {
            // Transient Undo and status notices float independently above the tab bar
            // without shifting scroll safe-area insets when they appear or dismiss.
            Group {
                switch BottomAccessory.resolve(menuOpen: false, undo: store.lastChange, notice: store.notice) {
                case .none: EmptyView()
                case .undo: UndoAccessory().accessoryCapsule()
                case .notice(let notice): NoticeAccessory(notice: notice).accessoryCapsule()
                }
            }
            .padding(.bottom, isSettingsShown ? 12 : barHeight + 8)
            .readableContentWidth(460)
            .animation(reduceMotion ? nil : .appSmooth, value: isSettingsShown)
            .animation(reduceMotion ? nil : .appSmooth, value: store.lastChange != nil || store.notice != nil)
        }
        .task {
            guard !entranceSettled else { return }
            if router.didSettleAddEntrance || reduceMotion {
                entranceSettled = true
                router.didSettleAddEntrance = true
                return
            }
            await Task.yield()
            guard !Task.isCancelled else { return }
            router.didSettleAddEntrance = true
            withAnimation(reduceMotion ? nil : .appCard) { entranceSettled = true }
        }
        .onChange(of: store.lastChange) { _, change in
            if case .saved = change { saveCount += 1 }
            registerShakeToUndo(change)
        }
    }

    /// Overlay obstruction plus breathing room, relative to the same bottom safe-area
    /// boundary as the scroll views. The home-indicator inset stays system-owned.
    private var clearance: CGFloat {
        isSettingsShown ? 0 : barHeight + Metrics.rowSpacing
    }

    private var isSettingsShown: Bool {
        router.selectedTab == .today && router.todayDestination == .settings
    }

    /// Shake to undo, with the system's "Undo Delete Coffee" alert.
    private func registerShakeToUndo(_ change: UndoableChange?) {
        guard let undoManager else { return }
        undoManager.removeAllActions(withTarget: store)
        guard let change else { return }
        undoManager.registerUndo(withTarget: store) { store in
            MainActor.assumeIsolated { store.undoLastChange() }
        }
        undoManager.setActionName(change.actionName)
    }
}

private extension View {
    /// Undo and notices as a glass capsule above the tab bar.
    func accessoryCapsule() -> some View {
        padding(.horizontal, 16)
            .frame(minHeight: 48)
            .koppiFunctionalSurface()
            .containerHorizontalMargins()
            .transition(.appRise(distance: 24))
    }
}

/// Native scroll content margins read inside each tab's NavigationStack.
extension EnvironmentValues {
    @Entry var tabBarClearance: CGFloat = 0
}
