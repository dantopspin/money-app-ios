import SwiftUI

/// Permission priming: explain first, then the system prompt from the footer button.
struct RemindersStep: View {
    var body: some View {
        QuestionScaffold(title: "Want a nudge before bills are due?", subtitle: "One reminder the day before. Never ads.") {
            VStack(alignment: .leading, spacing: 14) {
                ReminderExample(systemImage: "house", title: "Rent is due tomorrow", detail: "£550 is already counted in your daily number.")
                ReminderExample(systemImage: "sun.max", title: "Good morning", detail: "You can spend £53 today.")
            }
        }
    }
}

private struct ReminderExample: View {
    let systemImage: String
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CategoryIcon(systemImage: systemImage)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.rowTitle)
                Text(detail)
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .combine)
    }
}
