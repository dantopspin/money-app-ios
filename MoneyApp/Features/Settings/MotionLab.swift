#if DEBUG
import SwiftUI
import QuartzCore

/// Local previews only. No overrides escape this screen.
struct MotionLab: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var simulateReduced = false
    @State private var slow = false
    @State private var expanded = false
    @State private var expansion = false
    @State private var duration = 0.32
    @State private var bounce = 0.10
    @State private var selection = 0
    @State private var impact = 0
    @State private var success = 0

    private var reduced: Bool { reduceMotion || simulateReduced }

    var body: some View {
        Form {
            Section {
                Picker("Motion", selection: $expansion) {
                    Text("Card").tag(false)
                    Text("Expansion").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: expansion) { resetCandidate() }

                HStack(spacing: 12) {
                    sample("Current", spring: expansion ? .appExpand : .appCard)
                    sample("Candidate", spring: .labSpring(duration: duration, bounce: bounce))
                }
                Button("Replay") { expanded.toggle() }
                    .buttonStyle(.pressableAction)
                DisplayCadence()
            } footer: {
                Text("Display callbacks only. Tap Replay to compare both directions.")
            }

            Section("Candidate") {
                LabeledContent("Duration", value: "\(Int((duration * 1000).rounded())) ms")
                Slider(value: $duration, in: 0.1...0.8, step: 0.01)
                    .accessibilityLabel(Text("Duration"))
                LabeledContent("Bounce", value: bounce.formatted(.percent))
                Slider(value: $bounce, in: 0...0.3, step: 0.01)
                    .accessibilityLabel(Text("Bounce"))
                Button("Reset preview", action: resetCandidate)
                Toggle("Slow motion", isOn: $slow)
                Toggle("Reduce Motion", isOn: $simulateReduced)
                    .disabled(reduceMotion)
            }
            Section("Haptics") {
                Button("Selection") { selection += 1 }
                    .haptic(.selection, trigger: selection)
                Button("Light impact") { impact += 1 }
                    .haptic(.impact(weight: .light), trigger: impact)
                Button("Success") { success += 1 }
                    .haptic(.success, trigger: success)
            }
        }
        .navigationTitle("Motion Lab")
        .onAppear { simulateReduced = reduceMotion }
        .onChange(of: reduceMotion) { _, value in simulateReduced = value }
    }

    private func resetCandidate() {
        duration = expansion ? 0.40 : 0.32
        bounce = expansion ? 0.08 : 0.10
    }

    private func sample(_ name: LocalizedStringKey, spring: Animation) -> some View {
        VStack {
            Text(name).font(.rowDetail)
            RoundedRectangle(cornerRadius: Metrics.tileRadius)
                .fill(Palette.violetText)
                .frame(height: 64)
                .scaleEffect(expansion && !expanded && !reduced ? 0.65 : 1)
                .offset(y: expansion || reduced ? 0 : (expanded ? -18 : 18))
                .opacity(reduced && !expanded ? 0.55 : 1)
                .animation(reduced ? nil : spring.speed(slow ? 0.25 : 1), value: expanded)
                .frame(height: 110)
        }
    }
}

/// Count display-link callbacks, not rendered frames. Publish once per second
/// to avoid invalidating the spring samples on every refresh.
private struct DisplayCadence: View {
    @StateObject private var meter = DisplayMeter()
    @Environment(\.scenePhase) private var phase

    var body: some View {
        LabeledContent("Display callbacks/s", value: meter.rate.map { String($0) } ?? "—")
            .monospacedDigit()
            .onChange(of: phase, initial: true) { _, new in
                if new == .active { meter.start() } else { meter.stop() }
            }
            .onDisappear { meter.stop() }
    }
}

@MainActor
private final class DisplayMeter: NSObject, ObservableObject {
    @Published private(set) var rate: Int?
    private var link: CADisplayLink?
    private var startTime: CFTimeInterval?
    private var count = 0

    func start() {
        guard link == nil else { return }
        let displayLink = CADisplayLink(target: self, selector: #selector(tick(_:)))
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
    }

    func stop() {
        link?.invalidate()
        link = nil
        startTime = nil
        count = 0
        rate = nil
    }

    @objc private func tick(_ sender: CADisplayLink) {
        guard let startTime else { self.startTime = sender.timestamp; return }
        count += 1
        let elapsed = sender.timestamp - startTime
        guard elapsed >= 1 else { return }
        rate = Int((Double(count) / elapsed).rounded())
        self.startTime = sender.timestamp
        count = 0
    }
}
#endif
