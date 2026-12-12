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

    // Keep the security-scoped URL in memory only, until setup creates the card.
    var onboardingCSV: URL?

    enum ExternalRoute: Equatable {
        case today, plan, add, voice, checkList, settings
    }
    private(set) var deferredRoute: ExternalRoute?

    /// Latest sanitized route wins; no URL payload or financial data is retained.
    func receive(_ route: ExternalRoute, isReady: Bool, locked: Bool) {
        guard isReady else { return }
        if locked {
            deferredRoute = route
        } else {
            deferredRoute = nil
            applyExternal(route)
        }
    }

    func replayDeferred(isReady: Bool, locked: Bool) {
        guard isReady, !locked, let route = deferredRoute else { return }
        deferredRoute = nil
        applyExternal(route)
    }

    func clearForLock() {
        cancelManualEntryHandoff()
        sheet = nil
        todayDestination = nil
        historyDestination = nil
        isAddMenuOpen = false
        isTouring = false
        reviewSavedPaymentID = nil
    }

    func clearForWriteBlock() {
        deferredRoute = nil
        clearForLock()
    }

    private func applyExternal(_ route: ExternalRoute) {
        clearForLock()
        selectedTab = .today
        switch route {
        case .today: break
        case .plan: selectedTab = .plan
        case .add: presentAdd()
        case .voice: presentVoice()
        case .checkList: presentCheckList()
        case .settings: presentSettings()
        }
    }

    var selectedTab: AppTab = .today
    var historyDestination: HistoryDestination?
    /// Emitted whenever the user taps the already-active tab so that tab can pop
    /// to root (if drilled down) or smoothly scroll to the top (if already at root).
    struct TabRetapEvent: Equatable {
        let tab: AppTab
        let nonce: Int
    }
    var tabRetapEvent: TabRetapEvent?
    @ObservationIgnored private var retapNonce = 0

    /// Switches tabs immediately or emits a re-tap reset event when tapping the active tab.
    func handleTabTap(_ tab: AppTab) {
        isAddMenuOpen = false
        if selectedTab == tab {
            retapNonce += 1
            tabRetapEvent = TabRetapEvent(tab: tab, nonce: retapNonce)
        } else {
            selectedTab = tab
        }
    }
    @ObservationIgnored var didSettleAddEntrance = false
    /// Debug screenshots only: opens the + menu on launch.
    var showsAddMenuForScreenshot = false
    /// App opens this run: the cold launch is 1, each return from the background adds one.
    /// Pulling down Notification or Control Center (inactive → active) isn't an open.
    private(set) var opens = 1
    @ObservationIgnored private var backgroundedAt: ContinuousClock.Instant?
    @ObservationIgnored private(set) var shouldRollOnOpen = true
    @ObservationIgnored var didIntroducePlans = false
    /// The open that Today's number last rolled for, so it rolls once per open.
    @ObservationIgnored var rolledForOpen = 0

    func sceneDidEnterBackground(at instant: ContinuousClock.Instant = .now) {
        if backgroundedAt == nil { backgroundedAt = instant }
    }

    func sceneDidBecomeActive(at instant: ContinuousClock.Instant = .now) {
        guard let backgroundedAt else { return }
        self.backgroundedAt = nil
        shouldRollOnOpen = instant - backgroundedAt >= .seconds(10)
        opens += 1
    }

    /// The one window-level sheet that's up, if any. One value instead of a flag per
    /// sheet, so two can never be "open" at once and a new request replaces the old.
    var sheet: AppSheet?
    private(set) var pendingManualEntry = false

    /// Present Add only after the receipt sheet has actually dismissed.
    func requestManualEntryFromReceipt() {
        guard sheet == .snap else { return }
        pendingManualEntry = true
        sheet = nil
    }

    @discardableResult
    func completeManualEntryHandoff(isReady: Bool, locked: Bool) -> Bool {
        guard pendingManualEntry else { return false }
        pendingManualEntry = false
        guard isReady, !locked, sheet == nil else { return false }
        presentAdd()
        return true
    }

    func cancelManualEntryHandoff() { pendingManualEntry = false }

    /// One-shot event emitted only after the root Add sheet has dismissed.
    var reviewSavedPaymentID: UUID?

    /// The button the Add sheet grows out of; nil from a widget, link or shortcut.
    var addSourceID: String? {
        guard case .add(let source) = sheet else { return nil }
        return source
    }

    func presentAdd() {
        presentAdd(from: nil)
    }

    func presentAdd(from sourceID: String?) {
        cancelManualEntryHandoff()
        isAddMenuOpen = false
        sheet = .add(source: sourceID)
    }

    func presentVoice() {
        cancelManualEntryHandoff()
        isAddMenuOpen = false
        sheet = .voice
    }

    func presentSnap() {
        cancelManualEntryHandoff()
        isAddMenuOpen = false
        sheet = .snap
    }

    func presentCheckList() {
        cancelManualEntryHandoff()
        isAddMenuOpen = false
        sheet = .checkList
    }

    /// Settings is a full page pushed on Today, not a sheet.
    func presentSettings() {
        cancelManualEntryHandoff()
        sheet = nil
        isAddMenuOpen = false
        isTouring = false
        selectedTab = .today
        todayDestination = .settings
    }

    /// External entry points (notifications, system Notification Settings) must not
    /// queue Settings while onboarding is still running.
    func presentSettingsIfReady(isReady: Bool? = nil) {
        guard isReady ?? self.isReady else { return }
        receive(.settings, isReady: true, locked: isReady == nil && AppLock.shared.isLocked)
    }

    /// Clears transient navigation and modal state when entering or leaving onboarding.
    func resetForOnboarding() {
        clearForWriteBlock()
        selectedTab = .today
    }

    /// What Today has pushed, if anything. Settings hides the tab bar.
    var todayDestination: TodayDestination?
    /// Set by RootView when onboarding finishes; Today's card stack reads it once to
    /// play its arrival (cards rising into place) and clears it.
    @ObservationIgnored var isArrivingFromOnboarding = false
    /// True while the first-run tour is on screen. The tab bar dims and stops taking
    /// taps and VoiceOver focus, so the tour is modal across the whole window.
    var isTouring = false
    /// True while the floating + menu is open. Mirrored here so Today's tour gate
    /// and programmatic navigation never collide with the menu dimmer.
    var isAddMenuOpen = false

    /// Nothing outside the app may open a screen before onboarding is done.
    private var isReady: Bool {
        UserDefaults.standard.bool(forKey: "hasFinishedOnboarding")
    }

    /// Links from the widget: moneyapp://today and moneyapp://add.
    /// Anyone can call a URL scheme, so it only ever opens screens: it never
    /// saves, deletes or reads out data, and unknown hosts do nothing.
    func open(_ url: URL) {
        open(url, isReady: isReady, locked: AppLock.shared.isLocked)
    }

    func open(_ url: URL, isReady: Bool, locked: Bool = false) {
        guard url.scheme == "moneyapp", isReady else { return }
        switch url.host() {
        case "today": receive(.today, isReady: true, locked: locked)
        case "plan": receive(.plan, isReady: true, locked: locked)
        case "add": receive(.add, isReady: true, locked: locked)
        default: break
        }
    }

    func perform(_ action: QuickAction) {
        let route: ExternalRoute = switch action {
        case .add: .add
        case .voice: .voice
        case .checkList: .checkList
        }
        receive(route, isReady: isReady, locked: AppLock.shared.isLocked)
    }
}

/// The sheets the window can show. Add carries the button it grows out of.
enum AppSheet: Identifiable, Hashable {
    case add(source: String?)
    case voice
    case snap
    case importFile
    case checkList

    var id: String {
        switch self {
        case .add: "add"
        case .voice: "voice"
        case .snap: "snap"
        case .importFile: "import"
        case .checkList: "checkList"
        }
    }
}
