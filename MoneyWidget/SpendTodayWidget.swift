import SwiftUI
import WidgetKit

/// "Can spend today": Home Screen (small, medium) and Lock Screen (circular,
/// rectangular, inline). Traty's widget shows a balance; ours shows the
/// bill-aware number.
struct SpendTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.widgetKind, provider: SpendTodayProvider()) { entry in
            SpendTodayWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "moneyapp://today"))
        }
        .configurationDisplayName("Can spend today")
        .description("Your daily number with bills already counted.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct SpendTodayWidgetView: View {
    let entry: SpendTodayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if entry.isCycleOver {
            VStack(spacing: 6) {
                Image(systemName: "arrow.clockwise.circle")
                    .font(.title2)
                Text("Payday's been. Open the app for your new number.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
        } else if let snapshot = entry.snapshot {
            switch family {
            case .systemMedium: MediumView(snapshot: snapshot)
            case .accessoryCircular: CircularView(snapshot: snapshot)
            case .accessoryRectangular: RectangularView(snapshot: snapshot)
            case .accessoryInline: Text(inlineText(snapshot))
            default: SmallView(snapshot: snapshot)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "circle.dashed")
                    .font(.title2)
                Text("Open the app to set up your plan")
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
        }
    }

    private func inlineText(_ snapshot: WidgetSnapshot) -> String {
        let amount = snapshot.format(abs(snapshot.remainingToday))
        return snapshot.isOver ? String(localized: "\(amount) over today") : String(localized: "\(amount) to spend today")
    }
}

/// Spec colours (violet ring, red when over), set in code because the widget
/// has no access to the app's asset catalog.
enum WidgetPalette {
    static let violet = Color(red: 0.60, green: 0.56, blue: 1.0)
    static let lavender = Color(red: 0.93, green: 0.90, blue: 1.0)
    static let over = Color(red: 0.85, green: 0.23, blue: 0.25)
}

/// Full colour: violet ring, red when over. In the clear (Liquid Glass) and tinted
/// Home Screen styles and on the Lock Screen, the system recolours the widget: the
/// ring and the amount join the accent group so they take the tint, the track
/// drops back to a faint primary, and "Over today" says in words what red said.
private struct WidgetRing: View {
    let snapshot: WidgetSnapshot
    var lineWidth = 10.0
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: snapshot.ringProgress)
                .stroke(progressColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
    }

    private var isFullColor: Bool { renderingMode == .fullColor }

    private var trackColor: Color {
        isFullColor ? WidgetPalette.lavender.opacity(0.6) : Color.primary.opacity(0.18)
    }

    private var progressColor: Color {
        guard isFullColor else { return .primary }
        return snapshot.isOver ? WidgetPalette.over : WidgetPalette.violet
    }
}

/// The big amount: red when over in full colour, accent-tinted otherwise.
private struct WidgetAmount: ViewModifier {
    let isOver: Bool
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        content
            .foregroundStyle(renderingMode == .fullColor && isOver ? WidgetPalette.over : .primary)
            .widgetAccentable()
    }
}

private struct SmallView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WidgetRing(snapshot: snapshot, lineWidth: 8)
                .frame(width: 44, height: 44)
            Spacer(minLength: 0)
            Text(snapshot.isOver ? "Over today" : "Can spend today")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(snapshot.format(abs(snapshot.remainingToday)))
                .font(.system(.title, design: .rounded, weight: .semibold))
                .modifier(WidgetAmount(isOver: snapshot.isOver))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(.numericText(value: Double(snapshot.remainingToday)))
            Text("Payday in ^[\(snapshot.daysUntilPayday) day](inflect: true)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct MediumView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                WidgetRing(snapshot: snapshot, lineWidth: 10)
                Text(snapshot.format(abs(snapshot.remainingToday), showsFraction: false))
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .modifier(WidgetAmount(isOver: snapshot.isOver))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 14)
            }
            .frame(width: 110, height: 110)

            VStack(alignment: .leading, spacing: 6) {
                Text(snapshot.isOver ? "Over today" : "Can spend today")
                    .font(.subheadline.weight(.semibold))
                Text("\(snapshot.format(snapshot.dailyAmount)) a day · payday in ^[\(snapshot.daysUntilPayday) day](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let name = snapshot.nextBillName, let amount = snapshot.nextBillAmount, let due = snapshot.nextBillDue {
                    Label {
                        Text("\(name) \(snapshot.format(amount, showsFraction: false)) \(due, format: .relative(presentation: .named))")
                    } icon: {
                        Image(systemName: "doc.text")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                Link(destination: URL(string: "moneyapp://add") ?? URL.homeDirectory) {
                    PillLabel(system: "Add payment", systemImage: "plus")
                        .background(.fill.secondary, in: .capsule)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct CircularView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        Gauge(value: snapshot.ringProgress) {
            Text("Today")
        } currentValueLabel: {
            Text(snapshot.format(abs(snapshot.remainingToday), showsFraction: false))
                .minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }
}

private struct RectangularView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.isOver ? "Over today" : "Can spend today")
                .font(.caption)
                .widgetAccentable()
            Text(snapshot.format(abs(snapshot.remainingToday)))
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("Payday in ^[\(snapshot.daysUntilPayday) day](inflect: true)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview(as: .systemSmall) {
    SpendTodayWidget()
} timeline: {
    SpendTodayEntry(date: .now, snapshot: .placeholder)
}
