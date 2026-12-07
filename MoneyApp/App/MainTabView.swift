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
    @State private var presentation = AddBarPresentation.enteringClosed
    private var isAddMenuOpen: Bool {
        get { presentation.isOpen }
        nonmutating set { presentation.setOpen(newValue) }
    }
    private var menuBinding: Binding<Bool> {
        Binding(get: { isAddMenuOpen }, set: { isAddMenuOpen = $0 })
    }
    /// +1 per new payment saved; the + acknowledges each one. Only goes up, so the
    /// Undo window closing later doesn't bounce it again.
    @State private var saveCount = 0
    private var entranceSettled: Bool { presentation.isSettled }
    /// The floating bar's measured height; seed the standard compact size.
    @State private var barHeight: CGFloat = 54
    @Namespace private var addMenuGlass

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            Tab(value: AppTab.today) {
                TodayView().toolbarVisibility(.hidden, for: .tabBar)
                    .accessibilityHidden(isAddMenuOpen)
            }
            Tab(value: AppTab.history) {
                HistoryView().toolbarVisibility(.hidden, for: .tabBar)
                    .accessibilityHidden(isAddMenuOpen)
            }
            Tab(value: AppTab.plan) {
                PlanView().toolbarVisibility(.hidden, for: .tabBar)
                    .accessibilityHidden(isAddMenuOpen)
            }
        }
        .environment(\.tabBarClearance, clearance)
        // Dimmer is below the floating controls and owns only its own animation.
        .overlay {
            ZStack {
                if isAddMenuOpen {
                    Button { isAddMenuOpen = false } label: {
                        Palette.ink.opacity(0.22).ignoresSafeArea()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Close"))
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .appSnappy, value: isAddMenuOpen)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if !isSettingsShown, isAddMenuOpen {
                    AddMenuItems(glass: addMenuGlass) { mode in
                        isAddMenuOpen = false
                        switch mode {
                        case .type: router.presentAdd()
                        case .say: router.presentVoice()
                        case .snap: router.presentSnap()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .containerHorizontalMargins()
                    .padding(.bottom, 4)
                    .transition(reduceMotion ? .opacity : .offset(y: 8).combined(with: .opacity))
                }

                switch BottomAccessory.resolve(menuOpen: isAddMenuOpen, undo: store.lastChange, notice: store.notice) {
                case .none: EmptyView()
                case .undo: UndoAccessory().accessoryCapsule()
                case .notice(let notice): NoticeAccessory(notice: notice).accessoryCapsule()
                }
                // Settings is a full page: no tab bar under it, as on the board.
                if !isSettingsShown {
                    AppTabBar(
                        selection: $router.selectedTab,
                        isAddMenuOpen: menuBinding,
                        saves: saveCount,
                        entranceSettled: entranceSettled,
                        onRetap: { router.handleTabTap($0) }
                    )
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
            .animation(reduceMotion ? nil : .appMorph, value: isAddMenuOpen)
            .animation(reduceMotion ? nil : .appSmooth, value: isSettingsShown)
            .animation(reduceMotion ? nil : .appSmooth, value: store.lastChange != nil || store.notice != nil)
        }
        .accessibilityAction(.escape) { isAddMenuOpen = false }
        .onAppear {
            if router.showsAddMenuForScreenshot { isAddMenuOpen = true }
        }
        .task {
            guard !entranceSettled else { return }
            if router.didSettleAddEntrance || reduceMotion {
                presentation.settle()
                router.didSettleAddEntrance = true
                return
            }
            await Task.yield()
            guard !Task.isCancelled else { return }
            router.didSettleAddEntrance = true
            withAnimation(reduceMotion ? nil : .appCard) { presentation.settle() }
        }
        .onChange(of: isAddMenuOpen) { _, open in
            if router.isAddMenuOpen != open { router.isAddMenuOpen = open }
            if open { store.clearUndo() }
        }
        .onChange(of: router.isAddMenuOpen) { _, open in
            if isAddMenuOpen != open { isAddMenuOpen = open }
        }
        .onChange(of: router.sheet) {
            if router.sheet != nil { isAddMenuOpen = false }
        }
        .onChange(of: isSettingsShown) { _, shown in
            if shown { isAddMenuOpen = false }
        }
        .onChange(of: router.isTouring) { _, touring in
            if touring { isAddMenuOpen = false }
        }
        .onChange(of: router.selectedTab) { _, _ in
            isAddMenuOpen = false
        }
        .onChange(of: router.todayDestination) { _, destination in
            if destination != nil { isAddMenuOpen = false }
        }
        .onChange(of: store.lastChange) { _, change in
            if case .saved = change { saveCount += 1 }
            registerShakeToUndo(change)
        }
    }

    /// No bar under Settings, so nothing to clear.
    private var clearance: CGFloat {
        isSettingsShown ? 0 : barHeight + 12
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
