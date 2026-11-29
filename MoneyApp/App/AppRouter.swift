import Observation

/// Window-level presentation state: which tab is showing and which sheets are up.
/// Lives at the scene root so any screen can open Add or the Check list.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .today
    var isAddPresented = false
    var isVoicePresented = false
    var isCheckListPresented = false
    var isSettingsPresented = false

    func presentAdd() {
        isAddPresented = true
    }

    func presentVoice() {
        isVoicePresented = true
    }

    func presentCheckList() {
        isCheckListPresented = true
    }

    func presentSettings() {
        isSettingsPresented = true
    }
}
