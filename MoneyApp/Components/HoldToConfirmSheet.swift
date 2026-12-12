import SwiftUI

/// The words and timing for a hold-to-confirm sheet.
/// Only for actions that can't be undone, like deleting all data.
struct HoldToConfirm {
    var symbol: String
    var title: LocalizedStringKey
    var message: LocalizedStringKey
    var holdLabel: LocalizedStringKey
    var workingLabel: LocalizedStringKey
    var doneLabel: LocalizedStringKey
    /// Shown when the action throws. Say what did and didn't happen.
    var failureMessage: LocalizedStringKey
    var caution: LocalizedStringKey?
    var accessibilityHint: LocalizedStringKey = "Opens a confirmation."
    var holdDuration: Duration = .seconds(1.5)
}

extension View {
    /// A small sheet whose button must be held down to confirm.
    /// - `action` runs once the hold completes. If it throws, the sheet says so and stays open.
    /// - `onFinish` runs only after a success, once the sheet is fully gone, so it can
    ///   close the screen underneath (e.g. Settings) without two dismissals racing.
    func holdToConfirm(
        _ confirm: HoldToConfirm,
        isPresented: Binding<Bool>,
        action: @escaping @MainActor () async throws -> Void,
        onFinish: @escaping @MainActor () -> Void = {}
    ) -> some View {
        modifier(HoldToConfirmPresenter(confirm: confirm, isPresented: isPresented, action: action, onFinish: onFinish))
    }
}

private struct HoldToConfirmPresenter: ViewModifier {
    let confirm: HoldToConfirm
    @Binding var isPresented: Bool
    let action: @MainActor () async throws -> Void
    let onFinish: @MainActor () -> Void
    @State private var didSucceed = false

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: {
            guard didSucceed else { return }
            didSucceed = false
            onFinish()
        }) {
            HoldToConfirmSheet(confirm: confirm, action: action) { didSucceed = true }
        }
    }
}

/// Based on Kavsoft's CDialog, adapted: the fill is one linear animation and a
/// cancellable task (no polling timer), app tokens, Reduce Motion, a VoiceOver action
/// that asks for confirmation without holding, an honest failure state, and no confetti, because
/// deleting your data isn't a celebration.
///
/// Phases: idle → holding → (released early: idle) → working → done | failed → idle.
private struct HoldToConfirmSheet: View {
    let confirm: HoldToConfirm
    let action: @MainActor () async throws -> Void
    let onSuccess: @MainActor () -> Void

    private enum Phase { case idle, holding, working, done, failed }

    @State private var phase = Phase.idle
    @State private var progress = 0.0
    @State private var holdTask: Task<Void, Never>?
    @State private var completionTask: Task<Void, Never>?
    @State private var isAccessibilityConfirmationShown = false
    @State private var holdCount = 0
    /// The action threw: error haptic and shake.
    @State private var failCount = 0
    /// Let go before the time was up: a light tap and the shake, not an error.
    /// Letting go is a normal way to say no, so it mustn't feel like a failure.
    @State private var releaseCount = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The person can leave only when nothing is in flight.
    private var canLeave: Bool { phase == .idle || phase == .failed }

    var body: some View {
        ScrollView {
            VStack(spacing: Metrics.rowSpacing) {
                badge
                VStack(spacing: 8) {
                    Text(confirm.title)
                        .font(.questionTitle)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(phase == .failed ? confirm.failureMessage : confirm.message)
                        .font(.rowDetail)
                        .readingLineHeight(Metrics.readingLineHeight)
                        .foregroundStyle(phase == .failed ? Palette.over : Palette.iron)
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Metrics.rowSpacing) {
                holdButton
                if let caution = confirm.caution {
                    Text(caution)
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .overlay(alignment: .topLeading) {
            if canLeave {
                Button("Cancel", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .koppiGlassButton()
                    .padding(16)
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(420)])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(!canLeave)
        .onChange(of: scenePhase) { _, newPhase in
            // A call or the app switcher interrupts the hold: treat it as letting go.
            if newPhase != .active { release() }
        }
        .alert(confirm.title, isPresented: $isAccessibilityConfirmationShown) {
            Button("Cancel", role: .cancel) {}
            Button("Confirm", role: .destructive) { confirmWithoutHolding() }
        } message: {
            Text(confirm.message)
        }
        .onDisappear {
            holdTask?.cancel()
            completionTask?.cancel()
        }
        .haptic(.selection, trigger: holdCount)
        .haptic(.error, trigger: failCount)
        .haptic(.impact(weight: .light), trigger: releaseCount)
        .haptic(.success, trigger: phase == .done) { _, done in done }
    }

    private var tint: Color { phase == .done ? Palette.ok : Palette.over }

    private var badge: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.12))
            Circle()
                .stroke(tint.opacity(0.3), lineWidth: 2)
                .scaleEffect(phase == .holding && !reduceMotion ? 1.35 : 1)
                .opacity(phase == .holding && !reduceMotion ? 0 : 1)
                .animation(reduceMotion ? nil : .appSmooth, value: phase)
            Image.app(phase == .done ? "checkmark" : confirm.symbol)
                .font(.heroSymbol)
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.wiggle, options: .repeat(.continuous), isActive: phase == .holding && !reduceMotion)
        }
        .frame(width: 96, height: 96)
        .accessibilityHidden(true)
    }

    private var holdButton: some View {
        HStack(spacing: 8) {
            if phase == .working {
                ProgressView()
                    .tint(Palette.inkInverse)
            } else {
                Image.app(phase == .done ? "checkmark" : confirm.symbol)
            }
            Text(buttonLabel)
        }
        .font(.buttonLabel)
        .foregroundStyle(Palette.inkInverse)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: Metrics.primaryButtonHeight)
        .background(alignment: .leading) {
            Capsule()
                .fill(Palette.ink.opacity(0.25))
                .scaleEffect(x: progress, anchor: .leading)
        }
        .background(tint, in: .capsule)
        .clipShape(.capsule)
        .contentShape(.capsule)
        .keyframeAnimator(initialValue: 0.0, trigger: failCount + releaseCount) { [shakes = !reduceMotion] view, x in
            view.offset(x: shakes ? x : 0)
        } keyframes: { _ in
            for x in [6.0, -6, 4, -4, 2, 0] {
                CubicKeyframe(x, duration: 0.06)
            }
        }
        // The gesture only reports pressing; completion is timed by `holdTask`, so a
        // cancelled or interrupted gesture can never leave the sheet stuck mid-hold.
        .onLongPressGesture(minimumDuration: 600, maximumDistance: 40) {
        } onPressingChanged: { isPressing in
            isPressing ? begin() : release()
        }
        .allowsHitTesting(phase == .idle || phase == .holding || phase == .failed)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(buttonLabel)
        .accessibilityHint(confirm.accessibilityHint)
        .accessibilityAction {
            guard canLeave else { return }
            isAccessibilityConfirmationShown = true
        }
    }

    private var buttonLabel: LocalizedStringKey {
        switch phase {
        case .idle, .failed: confirm.holdLabel
        case .holding: "Keep holding"
        case .working: confirm.workingLabel
        case .done: confirm.doneLabel
        }
    }

    // MARK: Actions

    private func begin() {
        guard canLeave, !isAccessibilityConfirmationShown else { return }
        phase = .holding
        holdCount += 1
        withAnimation(.appHold(confirm.holdDuration)) { progress = 1 }
        holdTask = Task {
            do { try await Task.sleep(for: confirm.holdDuration) } catch { return }
            complete()
        }
    }

    /// Letting go, or an interruption, before the time is up.
    private func release() {
        guard phase == .holding else { return }
        holdTask?.cancel()
        holdTask = nil
        phase = .idle
        releaseCount += 1
        withAnimation(.appSmooth) { progress = 0 }
    }

    private func confirmWithoutHolding() {
        guard canLeave else { return }
        phase = .holding
        progress = 1
        complete()
    }

    private func complete() {
        guard phase == .holding else { return }
        holdTask = nil
        phase = .working
        completionTask = Task {
            guard !Task.isCancelled else { return }
            do {
                try await action()
            } catch {
                guard !Task.isCancelled else { return }
                failCount += 1
                withAnimation(.appSmooth) {
                    phase = .failed
                    progress = 0
                }
                return
            }
            // Recorded before the pause, so a dismissal from elsewhere still finishes the flow.
            guard !Task.isCancelled else { return }
            onSuccess()
            withAnimation(.appSnappy) { phase = .done }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }
}
