import Foundation

/// Debug builds only: CI launches the app with `-screenshotScreen plan` (and
/// `-hasFinishedOnboarding YES -hasSeenTour YES`) to photograph one screen with
/// the sample month. Lets screens be checked against the design boards without
/// a phone. Never compiled into release builds.
enum ScreenshotMode {
    #if DEBUG
    @MainActor
    static func apply(to router: AppRouter) {
        guard let screen = UserDefaults.standard.string(forKey: "screenshotScreen") else { return }
        switch screen {
        case "history": router.selectedTab = .history
        case "plan": router.selectedTab = .plan
        case "add": router.presentAdd()
        case "settings":
            // Pushed from Today once it's up, as a person does it: opening straight into
            // Settings showed a Back button that the real way in had lost.
            Task {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                router.presentSettings()
            }
        case "checklist": router.presentCheckList()
        case "addmenu": router.selectedTab = .today // XCUITest taps the actual native menu.
        default: router.selectedTab = .today
        }
    }
    #else
    @MainActor
    static func apply(to router: AppRouter) {}
    #endif
}
