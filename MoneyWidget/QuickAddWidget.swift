import AppIntents
import SwiftUI
import WidgetKit

struct QuickAddWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.quickAddWidgetKind, provider: SpendTodayProvider()) { entry in
            QuickAddWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "moneyapp://add"))
        }
        .configurationDisplayName("Koppi · Quick add")
        .description("Log your favorite recurring expenses with one tap.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct QuickAddWidgetView: View {
    let entry: SpendTodayEntry
    @Environment(\.widgetFamily) private var family

    private var presets: [WidgetSnapshot.QuickAddPreset] {
        entry.snapshot?.quickAddPresets ?? []
    }

    private var isLocked: Bool {
        entry.snapshot?.isBiometricLockEnabled == true
    }

    var body: some View {
        if entry.snapshot == nil {
            placeholder("Open Koppi to set up quick add")
        } else if isLocked {
            VStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .foregroundStyle(WidgetPalette.violet)
                Text("Unlock Koppi to log payments")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        } else if presets.isEmpty {
            placeholder("Save a favorite in Koppi for one-tap logging")
        } else {
            let maxCount = family == .systemMedium ? 3 : 2
            let pendingCount = PendingWidgetQuickAdd.loadQueue().count
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Quick add")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if pendingCount > 0 {
                        Text("\(pendingCount) queued")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WidgetPalette.violet)
                    }
                }
                ForEach(presets.prefix(maxCount)) { preset in
                    Button(intent: QuickAddWidgetIntent(preset: preset)) {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundStyle(WidgetPalette.violet)
                                .widgetAccentable()
                            Text(preset.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(WidgetSnapshot.format(preset.amountMinorUnits, currencyCode: preset.currencyCode, fractionDigits: preset.fractionDigits))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .privacySensitive()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(WidgetPalette.lavender.opacity(0.45), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func placeholder(_ message: LocalizedStringResource) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "plus.circle")
                .font(.title2)
            Text(message)
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
    }
}
