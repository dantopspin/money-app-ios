import SwiftUI

/// Today, History and Plan, with the design boards' bottom bar (AppTabBar): a glass
/// pill of tabs and a separate violet + whose menu grows up out of it. TabView keeps
/// each tab's state; its own bar is hidden. Undo and notices sit just above the bar.
struct MainTabView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The + menu. Closed whenever a sheet opens.
    @State private var isAddMenuOpen = false
    /// +1 per new payment saved; the + acknowledges each one. Only goes up, so the
    /// Undo window closing later doesn't bounce it again.
    @State private var saveCount = 0
    @State private var entranceSettled = false
    /// The floating bar's height, measured. TabView hosts each tab on its own, so
    /// the `safeAreaInset` below never reaches the tabs' scroll views (and the system
    /// bar they'd otherwise make room for is hidden): each tab gets this much clear
    /// inset of its own (`TabBarClearance`), so its last row scrolls up above the bar.
    @State private var barHeight: CGFloat = 0

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            Tab(value: AppTab.today) {
                TodayView().toolbarVisibility(.hidden, for: .tabBar)
                    .modifier(TabBarClearance(height: clearance))
                    .accessibilityHidden(isAddMenuOpen)
            }
            Tab(value: AppTab.history) {
                HistoryView().toolbarVisibility(.hidden, for: .tabBar)
                    .modifier(TabBarClearance(height: clearance))
                    .accessibilityHidden(isAddMenuOpen)
            }
            Tab(value: AppTab.plan) {
                PlanView().toolbarVisibility(.hidden, for: .tabBar)
                    .modifier(TabBarClearance(height: clearance))
                    .accessibilityHidden(isAddMenuOpen)
            }
        }
        // Dims the screen while the + menu is open; a tap anywhere closes it.
        .overlay {
            if isAddMenuOpen {
                Button { isAddMenuOpen = false } label: {
                    Palette.ink.opacity(0.22).ignoresSafeArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
                .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if !isAddMenuOpen, store.lastChange != nil {
                    UndoAccessory().accessoryCapsule()
                } else if !isAddMenuOpen, let notice = store.notice {
                    NoticeAccessory(notice: notice).accessoryCapsule()
                }
                // Settings is a full page: no tab bar under it, as on the board.
                if !isSettingsShown {
                    AppTabBar(selection: $router.selectedTab, isAddMenuOpen: $isAddMenuOpen, saves: saveCount, entranceSettled: entranceSettled) { mode in
                        switch mode {
                        case .type: router.presentAdd()
                        case .say: router.presentVoice()
                        case .snap: router.presentSnap()
                        }
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    // Under the tour's dimmer: the tour is modal, so the bar can't be used.
                    .opacity(router.isTouring ? 0.3 : 1)
                    .allowsHitTesting(!router.isTouring)
                    .accessibilityHidden(router.isTouring)
                    .animation(reduceMotion ? nil : .appSmooth, value: router.isTouring)
                    // The bar alone, not Undo above it: a toast that comes and goes
                    // for a few seconds shouldn't shift the page under your finger.
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                }
            }
            .animation(reduceMotion ? nil : .appSmooth, value: isSettingsShown)
            .animation(reduceMotion ? nil : .appSmooth, value: store.lastChange != nil || store.notice != nil)
        }
        .animation(reduceMotion ? nil : .appSnappy, value: isAddMenuOpen)
        .accessibilityAction(.escape) { isAddMenuOpen = false }
        .onAppear {
            if router.showsAddMenuForScreenshot { isAddMenuOpen = true }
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
        .onChange(of: isAddMenuOpen) { _, open in
            if open { store.clearUndo() }
        }
        .onChange(of: router.sheet) {
            if router.sheet != nil { isAddMenuOpen = false }
        }
        .onChange(of: store.lastChange) { _, change in
            if case .saved = change { saveCount += 1 }
            registerShakeToUndo(change)
        }
    }

    /// No bar under Settings, so nothing to clear.
    private var clearance: CGFloat {
        isSettingsShown ? 0 : barHeight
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

/// Room at the bottom of a tab for the floating bar: a clear inset, so content still
/// scrolls on behind the glass mid-scroll, but the last row comes to rest above it.
/// Lists and scroll views take it as their content inset; nothing pads twice.
struct TabBarClearance: ViewModifier {
    let height: CGFloat

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
