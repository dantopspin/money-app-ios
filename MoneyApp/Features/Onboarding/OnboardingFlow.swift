import SwiftUI

/// The first-run flow. One continuous space, not a stack of pushed pages: the
/// things that persist between steps (your card, your money, today's number) fly
/// from one step to the next (`OnboardingHero`), while each step's words and
/// controls hand over with a short directional blend. The main button sits in a
/// bottom safe-area bar on every screen. The setup steps
/// show four progress dots. With Reduce Motion nothing flies; steps crossfade.
struct OnboardingFlow: View {
    let onFinish: @MainActor () -> Void
    @Environment(MoneyStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = OnboardingModel()
    @State private var restored = false

    private var draftURL: URL {
        MoneySnapshot.directory.appending(path: MoneySnapshot.setupDraftName)
    }

    private var shouldCheckpoint: Bool {
        store === MoneyStore.shared && !store.isWriteBlocked &&
            UserDefaults.standard.string(forKey: "screenshotOnboardingStep") == nil
    }

    private func finishSetup() {
        if shouldCheckpoint { try? FileManager.default.removeItem(at: draftURL) }
        onFinish()
    }

    @Namespace private var heroes

    var body: some View {
        NavigationStack {
            ZStack {
                OnboardingStepView(model: model, onFinish: finishSetup)
                    .id(model.step)
                    // A container, so the step's identifier doesn't replace those of its controls.
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("onboarding-step-\(String(describing: model.step))")
                    .transition(stepTransition) // design-lint: ignore — stepTransition returns opacity with Reduce Motion.
                    .environment(\.heroNamespace, reduceMotion ? nil : heroes)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // The step handoff animates the content, not unrelated navigation or footer layout.
            .animation(reduceMotion ? .appSmooth : .appStep, value: model.step)
            .background(model.step.isDark ? Palette.obsidian : Palette.bone)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if model.canGoBack && model.step != .trial {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.backward", action: model.back)
                    }
                }
                if let index = model.step.setupIndex {
                    ToolbarItem(placement: .principal) {
                        SetupDots(index: index, count: OnboardingStep.setupCount)
                    }
                }
                if model.step == .welcome {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Language", selection: $appLanguage) {
                                ForEach(AppLanguage.allCases) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                        } label: {
                            Label { Text("App language") } icon: { Image.app("globe") }
                        }
                        .accessibilityLabel(Text("App language"))
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.step != .trial {
                    OnboardingFooter(model: model, finish: finishSetup)
                        .background(model.step.isDark ? Palette.obsidian : Palette.bone)
                }
            }
        }
        .environment(\.colorScheme, model.step.isDark ? .dark : colorScheme)
        .onAppear {
            guard !restored, shouldCheckpoint else { return }
            restored = true
            model.resume(at: draftURL)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, restored, shouldCheckpoint {
                try? model.checkpoint(at: draftURL)
            }
        }
        .onChange(of: appLanguage) { _, language in
            model.refreshBanks(locale: language.effectiveLocale())
        }
        .onChange(of: store.now) { _, now in
            model.syncClock(to: now)
        }
        // Step changes are acknowledged by the initiating control; avoid a second haptic.
    }

    /// A 28 pt drift says which way you went; the heroes carry the real movement.
    /// (Was a full-width push, which slid the heroes off with the page and broke them.)
    private var stepTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        let drift: CGFloat = model.isMovingBack ? -28 : 28
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: drift)),
            removal: .opacity.combined(with: .offset(x: -drift))
        )
    }
}

#Preview {
    OnboardingFlow { }
        .environment(MoneyStore.sample())
        .environment(AppRouter())
        .environment(PurchaseManager())
}
