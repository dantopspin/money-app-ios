import SwiftUI

struct RootView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .auto
    @AppStorage("importAfterOnboarding") private var importAfterOnboarding = false
    /// Pairs window-level sheets with the buttons they grow out of (`ZoomSource`).
    @Namespace private var zoom
    @State private var reviewSavedPaymentID: UUID?
    @State private var onboardingImport = false
    @State private var confirmReset = false
    @State private var resetError: String?
    @State private var retryFeedback: LocalizedStringResource?
    @State private var retryFailedTicks = 0

    var body: some View {
        @Bindable var router = router
        @Bindable var store = store

        ZStack {
            if store.isWriteBlocked {
                ScrollView {
                    VStack(spacing: 16) {
                        Text("Your saved data is unavailable")
                            .font(.sectionTitle)
                            .multilineTextAlignment(.center)
                        Text("Your records are protected. Try again after unlocking your iPhone, or update Koppi if your data was saved by a newer version.")
                            .font(.rowDetail)
                            .multilineTextAlignment(.center)
                        if let failure = store.loadFailure {
                            Text(failure.reason)
                                .font(.rowDetail)
                                .multilineTextAlignment(.center)
                            if let keptAs = failure.keptAs {
                                Text("Recovery copy: \(keptAs)")
                                    .font(.rowDetail)
                                    .multilineTextAlignment(.center)
                            }
                            if failure.needsNewerApp {
                                Text("Update Koppi to open your saved data.")
                                    .font(.rowDetail)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        if let retryFeedback {
                            Text(retryFeedback)
                                .font(.rowDetail)
                                .foregroundStyle(Palette.over)
                                .multilineTextAlignment(.center)
                        }
                        PrimaryActionButton("Try again") { retryBlockedLoad() }
                        Button("Delete saved data and start again", role: .destructive) { confirmReset = true }
                            .frame(minHeight: Metrics.minTapTarget)
                        if let resetError {
                            Text(resetError)
                                .font(.rowDetail)
                                .foregroundStyle(Palette.over)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }
                .haptic(.error, trigger: retryFailedTicks)
            } else if hasFinishedOnboarding {
                MainTabView()
                    .transition(.opacity)
            } else if store.defaultCardID != nil && store.cards.contains(where: { $0.id == store.defaultCardID }) {
                // Build 11 saved the setup card before showing the paywall.
                // A crash there can leave a real ledger and an unset completion flag.
                // Never run destructive setup over it or expose balances before unlock.
                Button("Continue with saved plan") {
                    AppLock.shared.updateOnboarding(true)
                    hasFinishedOnboarding = true
                    hasSeenTour = true
                    importAfterOnboarding = false
                    router.onboardingCSV = nil
                    try? FileManager.default.removeItem(at: MoneySnapshot.directory.appending(path: MoneySnapshot.setupDraftName))
                    store.publishWidgetSnapshot()
                }
                .koppiGlassProminentButton()
            } else {
                OnboardingFlow(onFinish: finishOnboarding)
                    .transition(.opacity)
            }
        }
        .animation(.appSmooth, value: hasFinishedOnboarding)
        .environment(\.zoomNamespace, zoom)
        // Each sheet grows out of the control that asked for it and shrinks back into it
        // on dismiss, including an interactive swipe down. No source on screen: a plain sheet.
        .sheet(item: store.isWriteBlocked || !hasFinishedOnboarding ? .constant(nil) : $router.sheet, onDismiss: {
            onboardingImport = false
            router.onboardingCSV = nil
            defer { reviewSavedPaymentID = nil }
            if router.completeManualEntryHandoff(isReady: hasFinishedOnboarding && !store.isWriteBlocked, locked: AppLock.shared.isLocked) { return }
            guard router.sheet == nil, hasFinishedOnboarding, !store.isWriteBlocked else { return }
            router.reviewSavedPaymentID = reviewSavedPaymentID
        }) { sheet in
            FinanceRevealGate {
                switch sheet {
                case .add:
                    AddPaymentSheet(onNewPaymentSaved: { reviewSavedPaymentID = $0 })
                        .navigationTransition(.zoom(sourceID: ZoomSource.add, in: zoom))
                case .voice:
                    VoiceEntrySheet { }
                        .navigationTransition(.zoom(sourceID: ZoomSource.add, in: zoom))
                case .snap:
                    SnapReceiptSheet { }
                        .navigationTransition(.zoom(sourceID: ZoomSource.add, in: zoom))
                case .importFile:
                    ImportSheet(initialURL: onboardingImport ? router.onboardingCSV : nil, preserveBalance: onboardingImport)
                case .checkList:
                    CheckListSheet()
                        .navigationTransition(.zoom(sourceID: ZoomSource.checkList, in: zoom))
                }
            }
        }
        .confirmationDialog("Permanently delete your saved data?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Delete saved data", role: .destructive) {
                do { try store.startFresh() } catch { resetError = error.localizedDescription }
            }
        } message: {
            if store.sharing.isActive {
                Text("This removes your financial records and recovery copies from this iPhone, and it stops syncing your shared plan. The plan stays in iCloud for the others. It cannot be undone.")
            } else {
                Text("This removes your financial records and recovery copies from this iPhone. It cannot be undone.")
            }
        }
        .onChange(of: store.isWriteBlocked, initial: true) { _, blocked in
            if blocked {
                router.clearForWriteBlock()
                store.sharedWelcome = nil
            } else {
                retryFeedback = nil
                resetError = nil
            }
        }
        .onChange(of: hasFinishedOnboarding) { _, finished in
            if !finished {
                router.resetForOnboarding()
            }
        }
        .environment(\.hapticsEnabled, hapticsEnabled)
        .preferredColorScheme(appearance.colorScheme)
    }

    private func retryBlockedLoad() {
        store.retryLoad()
        if store.isWriteBlocked {
            retryFailedTicks &+= 1
            if store.loadFailure?.needsNewerApp == true {
                retryFeedback = "This data still requires a newer version of Koppi."
            } else {
                retryFeedback = "Still unable to open your saved data. Your recovery copy has been preserved."
            }
        } else {
            retryFeedback = nil
            resetError = nil
        }
    }

    /// Land directly on Today or the requested import without another modal tour.
    private func finishOnboarding() {
        // Arrival on Today: the number is the one onboarding ended on, so it doesn't
        // roll up again; the card stack rises into place, as the Card step built it.
        TodayAmountView.markSeen(store.allowance.remainingToday, currencyCode: store.currencyCode)
        router.resetForOnboarding()
        router.isArrivingFromOnboarding = true
        hasSeenTour = true
        UserDefaults.standard.set(store.now.timeIntervalSince1970, forKey: "today.setupDate")
        UserDefaults.standard.set(store.bills.isEmpty ? store.plan.end.timeIntervalSince1970 : 0, forKey: "today.noBillsUntil")
        hasFinishedOnboarding = true
        Task { await Reminders.reschedule(for: store) }
        store.publishWidgetSnapshot()
        // Chose "I already use another app" on Welcome. The tour waits for this sheet.
        if importAfterOnboarding {
            onboardingImport = true
            importAfterOnboarding = false
            router.sheet = .importFile
        }
    }
}

#Preview {
    RootView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
        .environment(PurchaseManager())
}
