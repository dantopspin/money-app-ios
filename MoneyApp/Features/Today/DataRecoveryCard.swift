import SwiftUI

/// Saved data was there and could not be read. It says so plainly rather than
/// starting again in silence: the file is kept, not overwritten, so whatever was
/// in it can still be recovered.
struct DataRecoveryCard: View {
    let failure: MoneyStore.LoadFailure
    let onDismiss: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(failure.needsNewerApp ? "Your data needs a newer Money" : "We couldn't open your saved data")
                    .font(.rowTitle)
            } icon: {
                Image.app("exclamationmark.triangle")
                    .foregroundStyle(Palette.careText)
            }

            Text(detail)
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)

            if !failure.needsNewerApp {
                Button("OK") { onDismiss() }
                    .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                    .buttonStyle(.pressableAction)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.cardRadius))
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        if failure.needsNewerApp {
            return AppLanguage.localized("\(failure.reason) Update Money and it will open as it was. Nothing is being saved until then, so nothing can be lost.", locale: locale)
        }
        guard let keptAs = failure.keptAs else {
            return AppLanguage.localized("Nothing has been overwritten. Set the app up again to carry on.", locale: locale)
        }
        return AppLanguage.localized("The file was kept as \(keptAs) and nothing has been overwritten. Set the app up again to carry on.", locale: locale)
    }
}
