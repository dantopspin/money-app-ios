import SwiftUI
import WidgetKit

struct SavingsGoalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.goalsWidgetKind, provider: SpendTodayProvider()) { entry in
            SavingsGoalsWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "moneyapp://plan"))
        }
        .configurationDisplayName("Koppi · Savings goals")
        .description("Track progress toward your account-linked savings goals.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

private struct SavingsGoalsWidgetView: View {
    let entry: SpendTodayEntry
    @Environment(\.widgetFamily) private var family

    private var goals: [WidgetSnapshot.GoalSummary] {
        entry.snapshot?.goals ?? []
    }

    var body: some View {
        if entry.snapshot == nil {
            emptyState("Open Koppi to set up your plan", symbol: "target")
        } else if entry.snapshot?.isBiometricLockEnabled == true {
            emptyState("Open Koppi to view your goals", symbol: "lock.fill")
        } else if goals.isEmpty {
            emptyState("Add a savings goal in Plan", symbol: "target")
        } else {
            switch family {
            case .accessoryRectangular:
                if let top = goals.first {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(top.name)
                            .font(.headline)
                            .lineLimit(1)
                            .privacySensitive()
                        ProgressView(value: top.progress)
                        Text("\(WidgetSnapshot.format(top.savedMinorUnits, currencyCode: top.currencyCode, fractionDigits: top.fractionDigits, showsFraction: false)) / \(WidgetSnapshot.format(top.targetMinorUnits, currencyCode: top.currencyCode, fractionDigits: top.fractionDigits, showsFraction: false))")
                            .font(.caption2)
                            .privacySensitive()
                    }
                }
            case .systemMedium:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Savings goals")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(goals.prefix(2)) { goal in
                        goalRow(goal)
                    }
                    Spacer(minLength: 0)
                }
            default:
                if let top = goals.first {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "target")
                                .foregroundStyle(WidgetPalette.violet)
                                .widgetAccentable()
                            Spacer()
                            Text("\(Int((top.progress * 100).rounded()))%")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .privacySensitive()
                        }
                        Text(top.name)
                            .font(.headline)
                            .lineLimit(2)
                            .privacySensitive()
                        ProgressView(value: top.progress)
                            .tint(WidgetPalette.violet)
                        Spacer(minLength: 0)
                        Text(WidgetSnapshot.format(top.savedMinorUnits, currencyCode: top.currencyCode, fractionDigits: top.fractionDigits, showsFraction: false))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .privacySensitive()
                        Text("of \(WidgetSnapshot.format(top.targetMinorUnits, currencyCode: top.currencyCode, fractionDigits: top.fractionDigits, showsFraction: false))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .privacySensitive()
                    }
                }
            }
        }
    }

    private func goalRow(_ goal: WidgetSnapshot.GoalSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(goal.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .privacySensitive()
                Spacer()
                Text("\(WidgetSnapshot.format(goal.savedMinorUnits, currencyCode: goal.currencyCode, fractionDigits: goal.fractionDigits, showsFraction: false)) / \(WidgetSnapshot.format(goal.targetMinorUnits, currencyCode: goal.currencyCode, fractionDigits: goal.fractionDigits, showsFraction: false))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .privacySensitive()
            }
            ProgressView(value: goal.progress)
                .tint(WidgetPalette.violet)
        }
    }

    private func emptyState(_ message: LocalizedStringResource, symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title2)
            Text(message)
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
    }
}
