import SwiftUI

/// Shown once, right after accepting a shared-plan invitation.
struct SharedPlanWelcome: Identifiable, Equatable {
    /// The person who invited them, when iCloud shares their name.
    let ownerName: String?
    var id: String { ownerName ?? "shared-plan" }
}

struct SharedPlanWelcomeSheet: View {
    let welcome: SharedPlanWelcome
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        FeatureIntroSheet(
            systemImage: "person.2.fill",
            title: title,
            points: [
                .init(systemImage: "circle.dashed", title: "One number for both of you",
                      detail: "You see the same daily number, worked out from the plan's limit and payday."),
                .init(systemImage: "person.crop.circle.badge.plus", title: "Payments you both add",
                      detail: "Each payment shows who added it, on both iPhones."),
                .init(systemImage: "lock", title: "Your cards stay yours",
                      detail: "Only payments and the plan are shared. Card balances never leave this iPhone."),
            ]
        ) {
            Label {
                Text("Shared through iCloud. There's no Money server, and you can leave any time in Plan → Spend together.")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            } icon: {
                Image(systemName: "icloud")
                    .foregroundStyle(Palette.violetText)
            }
        } onContinue: {
            dismiss()
        }
    }

    private var title: Text {
        if let ownerName = welcome.ownerName {
            Text("Welcome to \(ownerName)'s plan")
        } else {
            Text("You've joined a shared plan")
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        SharedPlanWelcomeSheet(welcome: SharedPlanWelcome(ownerName: "Alex"))
    }
}
