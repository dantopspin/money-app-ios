import SwiftUI
import WidgetKit

struct SubscriptionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.subscriptionsWidgetKind, provider: SpendTodayProvider()) { entry in
            SubscriptionsWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "moneyapp://plan"))
        }
        .configurationDisplayName("Koppi · Subscriptions")
        .description("See your next upcoming subscription renewals.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

private struct SubscriptionsWidgetView: View {
    let entry: SpendTodayEntry
    @Environment(\.widgetFamily) private var family

    private var renewals: [WidgetSnapshot.SubscriptionRenewal] {
        entry.snapshot?.upcomingSubscriptions ?? []
    }

    var body: some View {
        if entry.snapshot == nil {
            emptyState("Open Koppi to set up your plan", symbol: "repeat")
        } else if entry.snapshot?.isBiometricLockEnabled == true {
            emptyState("Open Koppi to view subscriptions", symbol: "lock.fill")
        } else if renewals.isEmpty {
            emptyState("No upcoming subscriptions", symbol: "repeat")
        } else {
            switch family {
            case .accessoryRectangular:
                if let next = renewals.first {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.name)
                            .font(.headline)
                            .lineLimit(1)
                            .privacySensitive()
                        Text(WidgetSnapshot.format(next.amountMinorUnits, currencyCode: next.currencyCode, fractionDigits: next.fractionDigits))
                            .font(.subheadline)
                            .privacySensitive()
                        Text(next.dueDate.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            case .systemMedium:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Upcoming renewals")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(renewals.prefix(3)) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .privacySensitive()
                                Text(item.dueDate.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(WidgetSnapshot.format(item.amountMinorUnits, currencyCode: item.currencyCode, fractionDigits: item.fractionDigits))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .privacySensitive()
                        }
                    }
                    Spacer(minLength: 0)
                }
            default:
                if let next = renewals.first {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "repeat")
                            .foregroundStyle(WidgetPalette.violet)
                            .widgetAccentable()
                        Spacer(minLength: 0)
                        Text(next.name)
                            .font(.headline)
                            .lineLimit(2)
                            .privacySensitive()
                        Text(WidgetSnapshot.format(next.amountMinorUnits, currencyCode: next.currencyCode, fractionDigits: next.fractionDigits))
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .privacySensitive()
                        Text("Renews \(next.dueDate.formatted(.dateTime.day().month(.abbreviated)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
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
