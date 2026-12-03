import SwiftUI
import StoreKit

/// Today, History and Plan, with the design boards' bottom bar (AppTabBar): a glass
/// pill of tabs and a separate violet + whose menu grows up out of it. TabView keeps
/// each tab's state; its own bar is hidden. Undo and notices sit just above the bar.
struct MainTabView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.undoManager) private var undoManager
    @Environment(\.requestReview) private var requestReview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The + menu. Closed whenever a sheet opens.
    @State private var isAddMenuOpen = false
    /// +1 per new payment saved; the + acknowledges each one. Only goes up, so the
    /// Undo window closing later doesn't bounce it again.
    @State private var saveCount = 0
    @State private var entranceSettled = false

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
                    .animation(.appSmooth, value: router.isTouring)
                }
            }
            .animation(.appSmooth, value: isSettingsShown)
            .animation(.appSmooth, value: store.lastChange != nil || store.notice != nil)
        }
        .animation(.appSnappy, value: isAddMenuOpen)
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
        .onChange(of: store.lastChange) { old, change in
            if case .saved = change { saveCount += 1 }
            registerShakeToUndo(change)
            askForReviewIfDone(after: old, now: change)
        }
    }

    private var isSettingsShown: Bool {
        router.selectedTab == .today && router.todayDestination == .settings
    }

    /// A save's Undo window just closed on its own: a natural stopping point.
    private func askForReviewIfDone(after old: UndoableChange?, now change: UndoableChange?) {
        guard !isAddMenuOpen, case .saved = old, change == nil, store.payments.contains(where: { $0.id == old?.payment.id }) else { return }
        guard ReviewMoments.isGoodMoment(paymentCount: store.payments.count) else { return }
        ReviewMoments.markAsked()
        requestReview()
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
            .glassEffect(.regular, in: .capsule)
            .containerHorizontalMargins()
            .transition(.appRise(distance: 24))
    }
}
