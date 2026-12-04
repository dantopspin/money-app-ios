import SwiftUI

/// Historical step identifier retained for onboarding state and screenshot tooling.
struct TrialStep: View {
    @Bindable var model: OnboardingModel
    var onFinish: @MainActor () -> Void = {}
    var body: some View {
        ProPlansView(onClose: onFinish)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.ground)
    }
}
