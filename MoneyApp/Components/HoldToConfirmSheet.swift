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
    var caution: LocalizedStringKey?
    var holdDuration: Duration = .seconds(1.5)
}

extension View {
    /// A small sheet whose button must be held down to confirm.
    /// - `action` runs once the hold completes.
    /// - `onFinish` runs after the sheet shows its done state, e.g. to close Settings.
    func holdToConfirm(
        _ content: HoldToConfirm,
        isPresented: Binding<Bool>,
        action: @escaping @MainActor () async -> Void,
        onFinish: @escaping @MainActor () -> Void = {}
    ) -> some View {
        sheet(isPresented: isPresented) {
            HoldToConfirmSheet(content: content, action: action, onFinish: onFinish)
        }
    }
}

/// Based on Kavsoft's CDialog, adapted: no polling timer (the fill is one linear
/// animation and the long-press gesture fires at the end), app tokens, Reduce Motion,
/// a VoiceOver action that confirms without holding, and no confetti, because
/// deleting your data isn't a celebration.
private struct HoldToConfirmSheet: View {
    let content: HoldToConfirm
    let action: @MainActor () async -> Void
    let onFinish: @MainActor () -> Void

    private enum Phase { case idle, holding, working, done }

    @State private var phase = Phase.idle
    @State private var progress = 0.0
    @State private var holdStart: ContinuousClock.Instant?
    @State private var holdCount = 0
    @State private var failCount = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Metrics.rowSpacing) {
            Spacer(minLength: 0)
            badge
            VStack(spacing: 8) {
                Text(content.title)
                    .font(.questionTitle)
                    .foregroundStyle(Palette.ink)
                Text(content.message)
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            Spacer(minLength: 0)
            holdButton
            if let caution = content.caution {
                Text(caution)
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topLeading) {
            if phase == .idle {
                Button("Cancel", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass)
                    .padding(16)
            }
        }
        .presentationDetents([.height(400)])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(phase != .idle)
        .haptic(.selection, trigger: holdCount)
        .haptic(.error, trigger: failCount)
        .haptic(.success, trigger: phase == .done)
    }

    private var tint: Color { phase == .done ? Palette.ok : Palette.over }

    private var badge: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.12))
            Circle()
                .stroke(Palette.over.opacity(0.3), lineWidth: 2)
                .scaleEffect(phase == .holding && !reduceMotion ? 1.35 : 1)
                .opacity(phase == .holding ? 0 : 1)
            Image(systemName: phase == .done ? "checkmark" : content.symbol)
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
                Image(systemName: phase == .done ? "checkmark" : content.symbol)
            }
            Text(buttonLabel)
        }
        .font(.buttonLabel)
        .foregroundStyle(Palette.inkInverse)
        .frame(maxWidth: .infinity, minHeight: Metrics.primaryButtonHeight)
        .background(alignment: .leading) {
            Capsule()
                .fill(Palette.ink.opacity(0.25))
                .scaleEffect(x: progress, anchor: .leading)
        }
        .background(tint, in: .capsule)
        .clipShape(.capsule)
        .contentShape(.capsule)
        .keyframeAnimator(initialValue: 0.0, trigger: failCount) { view, x in
            view.offset(x: reduceMotion ? 0 : x)
        } keyframes: { _ in
            for x in [6.0, -6, 4, -4, 2, 0] {
                CubicKeyframe(x, duration: 0.06)
            }
        }
        .onLongPressGesture(minimumDuration: content.holdDuration / .seconds(1), maximumDistance: 40) {
            complete()
        } onPressingChanged: { isPressing in
            isPressing ? begin() : release()
        }
        .allowsHitTesting(phase == .idle || phase == .holding)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(buttonLabel)
        .accessibilityHint("Confirms right away with VoiceOver.")
        .accessibilityAction { confirmWithoutHolding() }
    }

    private var buttonLabel: LocalizedStringKey {
        switch phase {
        case .idle: content.holdLabel
        case .holding: "Keep holding"
        case .working: content.workingLabel
        case .done: content.doneLabel
        }
    }

    private func begin() {
        guard phase == .idle else { return }
        phase = .holding
        holdStart = .now
        holdCount += 1
        withAnimation(.appHold(content.holdDuration)) { progress = 1 }
    }

    /// Called when the finger lifts. Too early is a failed hold; at the end it's
    /// the gesture's own completion, which `complete()` handles.
    private func release() {
        guard phase == .holding, let holdStart else { return }
        if ContinuousClock.now - holdStart < content.holdDuration - .milliseconds(50) {
            phase = .idle
            failCount += 1
            withAnimation(.appSmooth) { progress = 0 }
        }
    }

    private func confirmWithoutHolding() {
        guard phase == .idle else { return }
        phase = .holding
        progress = 1
        complete()
    }

    private func complete() {
        guard phase == .holding else { return }
        phase = .working
        Task {
            await action()
            withAnimation(.appSnappy) { phase = .done }
            try? await Task.sleep(for: .seconds(1))
            dismiss()
            onFinish()
        }
    }
}
