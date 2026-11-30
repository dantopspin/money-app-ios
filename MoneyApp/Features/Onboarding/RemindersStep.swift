import SwiftUI

/// Permission priming: show what the reminders will look like, then the system
/// prompt from the footer button. The two examples arrive one after the other,
/// the way they would on the Lock Screen.
struct RemindersStep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0

    var body: some View {
        QuestionScaffold(title: "Want a nudge before bills are due?", subtitle: "One reminder the day before. Never ads.") {
            VStack(alignment: .leading, spacing: 10) {
                if shown >= 1 {
                    ReminderExample(time: "6:00 PM", title: "Rent is due tomorrow", detail: "£550 is already counted in your daily number.")
                        .transition(reduceMotion ? .opacity : .appRise)
                }
                if shown >= 2 {
                    ReminderExample(time: "8:00 AM", title: "Good morning", detail: "You can spend £53 today.")
                        .transition(reduceMotion ? .opacity : .appRise)
                }
            }
            // Room for both, so nothing below jumps as they arrive.
            .frame(minHeight: 170, alignment: .top)
        }
        .haptic(.impact(flexibility: .soft, intensity: 0.5), trigger: shown)
        .task {
            guard shown == 0 else { return }
            for step in 1...2 {
                try? await Task.sleep(for: .seconds(step == 1 ? 0.35 : 0.7))
                withAnimation(.appCard) { shown = step }
            }
        }
    }
}

/// Looks like a notification banner: app glyph, name, time, title, body.
private struct ReminderExample: View {
    let time: LocalizedStringResource
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "circle.dashed")
                .font(.headline)
                .foregroundStyle(Palette.inkInverse)
                .frame(width: 38, height: 38)
                .background(Palette.violet, in: .rect(cornerRadius: Metrics.tileRadius))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                        .font(.rowTitle)
                    Spacer(minLength: 8)
                    Text(time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Example reminder: \(title). \(detail)"))
    }
}
