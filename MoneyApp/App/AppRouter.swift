import Foundation
import Observation

/// Window-level presentation state: which tab is showing and which sheets are up.
/// Lives at the scene root so any screen, a widget link, a Home Screen quick action
/// or a notification can open Add, the Check list or Settings.
@MainActor
@Observable
final class AppRouter {
    /// One per app: UIKit entry points (quick actions, notifications) have no environment.
    static let shared = AppRouter()

    var selectedTab: AppTab = .today
    var isAddPresented = false
    var isVoicePresented = false
    var isCheckListPresented = false
    var isSettingsPresented = false
    /// The button the Add sheet grows out of; nil from a widget, link or shortcut.
    private(set) var addSourceID: String?

    func presentAdd() {
        presentAdd(from: nil)
    }

    func presentAdd(from sourceID: String?) {
        addSourceID = sourceID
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

    /// Nothing outside the app may open a screen before onboarding is done.
    private var isReady: Bool {
        UserDefaults.standard.bool(forKey: "hasFinishedOnboarding")
    }

    /// Links from the widget: moneyapp://today and moneyapp://add.
    /// Anyone can call a URL scheme, so it only ever opens screens: it never
    /// saves, deletes or reads out data, and unknown hosts do nothing.
    func open(_ url: URL) {
        guard url.scheme == "moneyapp", isReady else { return }
        switch url.host() {
        case "today":
            dismissSheets()
            selectedTab = .today
        case "add":
            selectedTab = .today
            presentAdd()
        default:
            break
        }
    }

    func perform(_ action: QuickAction) {
        guard isReady else { return }
        dismissSheets()
        selectedTab = .today
        switch action {
        case .add: presentAdd()
        case .voice: presentVoice()
        case .checkList: presentCheckList()
        }
    }

    private func dismissSheets() {
        isAddPresented = false
        isVoicePresented = false
        isCheckListPresented = false
        isSettingsPresented = false
    }
}
