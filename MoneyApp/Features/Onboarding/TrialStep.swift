import SwiftUI

/// Soft trial offer after the plan. Prices are placeholders until StoreKit
/// products exist in App Store Connect. No invented reviews or stats.
struct TrialStep: View {
    @State private var choice: TrialPlanChoice = .yearly

    var body: some View {
        QuestionScaffold(title: "Try everything free for 7 days", subtitle: "Cancel any time in Settings. We'll remind you before it ends.") {
            VStack(alignment: .leading, spacing: 16) {
                TrialTimelineRow(systemImage: "lock.open", title: "Today", detail: "Your plan, the Check list and charts.")
                TrialTimelineRow(systemImage: "bell", title: "Day 5", detail: "A reminder that your trial ends soon.")
                TrialTimelineRow(systemImage: "star", title: "Day 7", detail: "Your plan starts. Cancel before and pay nothing.")
            }

            VStack(spacing: 10) {
                ForEach(TrialPlanChoice.allCases) { option in
                    ChoiceTile(title: option.title, systemImage: option.systemImage, isSelected: choice == option) {
                        withAnimation(.appSnappy) { choice = option }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: choice)
        }
    }
}

private struct TrialTimelineRow: View {
    let systemImage: String
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rowTitle)
                Text(detail).font(.rowDetail).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Palette.violetText)
        }
    }
}
