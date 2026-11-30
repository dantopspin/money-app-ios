import SwiftUI
import StoreKit

/// The system TabView gives us the real Liquid Glass tab bar: native scroll-edge
/// effects, minimise-on-scroll, VoiceOver, Dynamic Type and iPhone Duo's vertical bar.
/// The trailing circle is +, not a destination: picking it opens AddMenu (Type,
/// Say, Snap) and the selected tab stays put. Search lives in History.
struct MainTabView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.undoManager) private var undoManager
    @Environment(\.requestReview) private var requestReview
    /// The + menu. Closed whenever a sheet opens.
    @State private var isAddMenuOpen = false

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Today", systemImage: "circle.dashed", value: AppTab.today) {
                TodayView()
            }
            Tab("History", systemImage: "list.bullet", value: AppTab.history) {
                HistoryView()
            }
            Tab(value: AppTab.plan) {
                PlanView()
            } label: {
                Label { Text("Plan") } icon: { Image.app("calendar") }
            }
            Tab("Charts", systemImage: "chart.pie", value: AppTab.charts) {
                ChartsView()
            }
            // Its own glass circle at the trailing end of the bar. Never shown:
            // selecting it opens the + menu instead (see tabSelection).
            Tab(value: AppTab.add, role: .search) {
                Color.clear
            } label: {
                Label { Text("Add payment") } icon: { Image.app("plus") }
            }
        }
        .overlay {
            AddMenu(isOpen: $isAddMenuOpen) { mode in
                switch mode {
                case .type: router.presentAdd()
                case .say: router.presentVoice()
                case .snap: router.presentSnap()
                }
            }
        }
        .onChange(of: router.sheet) {
            if router.sheet != nil { isAddMenuOpen = false }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: store.lastChange != nil || store.notice != nil) {
            if store.lastChange != nil {
                UndoAccessory()
            } else if let notice = store.notice {
                NoticeAccessory(notice: notice)
            }
        }
        .onChange(of: store.lastChange) { old, change in
            registerShakeToUndo(change)
            askForReviewIfDone(after: old, now: change)
        }
    }

    /// Tabs navigate; the + circle toggles the menu and leaves the tab as it was,
    /// so its empty content never flashes.
    private var tabSelection: Binding<AppTab> {
        Binding {
            router.selectedTab
        } set: { tab in
            if tab == .add {
                isAddMenuOpen.toggle()
            } else {
                isAddMenuOpen = false
                router.selectedTab = tab
            }
        }
    }

    /// A save's Undo window just closed on its own: a natural stopping point.
    private func askForReviewIfDone(after old: UndoableChange?, now change: UndoableChange?) {
        guard case .saved = old, change == nil, store.payments.contains(where: { $0.id == old?.payment.id }) else { return }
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
