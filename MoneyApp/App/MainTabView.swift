import SwiftUI

/// The system TabView gives us the real Liquid Glass tab bar: native scroll-edge
/// effects, minimise-on-scroll, VoiceOver, Dynamic Type and iPhone Duo's vertical bar.
/// Tabs only navigate (HIG: tab bars aren't for actions). Adding a payment is
/// the prominent toolbar button on Today and History.
struct MainTabView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            Tab("Today", systemImage: "circle.dashed", value: AppTab.today) {
                TodayView()
            }
            Tab("History", systemImage: "list.bullet", value: AppTab.history) {
                HistoryView()
            }
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) {
                PlanView()
            }
            Tab("Charts", systemImage: "chart.pie", value: AppTab.charts) {
                ChartsView()
            }
            // Its own glass circle at the trailing end of the bar.
            Tab(value: AppTab.search, role: .search) {
                SearchView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: store.lastChange != nil) {
            UndoAccessory()
        }
        .onChange(of: store.lastChange) { _, change in
            registerShakeToUndo(change)
        }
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
