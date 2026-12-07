import SwiftUI

struct DebtRow: View {
    let debt: Debt
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = Metrics.rowIconSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: Metrics.rowSpacing))
        layout {
            HStack(spacing: Metrics.rowSpacing) {
                Text(initials)
                    .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .foregroundStyle(Palette.violetText)
                    .frame(width: min(avatarSize, 56), height: min(avatarSize, 56))
                    .background(Palette.lavender, in: .circle)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(debt.person)
                        .font(.rowTitle)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                    Text(subtitle)
                        .font(.rowDetail)
                        .foregroundStyle(isOverdue ? Palette.careText : Palette.iron)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                }
            }

            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }

            Text(debt.amount.formatted(locale: locale))
                .font(.rowValue)
                .strikethrough(!debt.isOpen)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
        }
        .frame(minHeight: Metrics.minTapTarget)
        .accessibilityElement(children: .combine)
    }

    private var initials: String {
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .abbreviated
        if let components = formatter.personNameComponents(from: debt.person) {
            let short = formatter.string(from: components)
            if !short.isEmpty { return short }
        }
        return String(debt.person.prefix(1)).uppercased()
    }

    private var isOverdue: Bool {
        guard debt.isOpen, let due = debt.dueDate else { return false }
        return due < Calendar.current.startOfDay(for: .now)
    }

    private var subtitle: String {
        if let settled = debt.settledOn {
            return String(localized: "Paid back \(settled.formatted(date: .abbreviated, time: .omitted))")
        }
        var parts: [String] = []
        if !debt.note.isEmpty { parts.append(debt.note) }
        if let due = debt.dueDate {
            parts.append(isOverdue
                ? String(localized: "Overdue since \(due.formatted(.dateTime.day().month()))")
                : String(localized: "Due \(due.formatted(.relative(presentation: .named)))"))
        }
        return parts.isEmpty ? String(localized: "No due date") : parts.formatted(.list(type: .and, width: .narrow))
    }
}
