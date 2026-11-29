import SwiftUI

/// The system TabView gives us the real Liquid Glass tab bar: native scroll-edge
/// effects, minimise-on-scroll, VoiceOver, Dynamic Type and iPhone Duo's vertical bar.
/// The middle "Add" tab opens the Add sheet instead of switching screens.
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
            Tab("Add", systemImage: "plus", value: AppTab.add) {
                Color.clear
            }
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) {
                PlanView()
            }
            Tab("Charts", systemImage: "chart.pie", value: AppTab.charts) {
                ChartsView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: store.lastChange != nil) {
            UndoAccessory()
        }
        .onChange(of: store.lastChange) { _, change in
            registerShakeToUndo(change)
        }
        .onChange(of: router.selectedTab) { oldValue, newValue in
            interceptAddTab(from: oldValue, to: newValue)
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

    private func interceptAddTab(from oldValue: AppTab, to newValue: AppTab) {
        guard newValue == .add else { return }
        router.selectedTab = oldValue
        router.presentAdd()
    }
}
