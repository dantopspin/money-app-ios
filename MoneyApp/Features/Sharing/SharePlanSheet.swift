@preconcurrency import CloudKit
import SwiftUI

/// Spend together: invite people to this plan through iCloud. Everyone sees the
/// same daily number; every payment shows who added it.
struct SharePlanSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @AppStorage(SharedPlanService.displayNameKey) private var displayName = ""
    @State private var planName = String(localized: "Our plan")
    @State private var isStopConfirmationShown = false
    @State private var isStopping = false

    var body: some View {
        let sharing = store.sharing

        NavigationStack {
            Form {
                if sharing.isActive {
                    activeSections(sharing)
                } else {
                    introSections(sharing)
                }

                if let error = sharing.lastError {
                    Section {
                        Label(error, systemImage: "exclamationmark.icloud")
                            .foregroundStyle(Palette.careText)
                    }
                }
            }
            .navigationTitle(sharing.isActive ? sharing.state?.planName ?? "" : String(localized: "Share this plan"))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmToolbarButton("Done") { dismiss() }
                }
            }
            .task {
                await sharing.loadShare()
            }
        }
    }

    @ViewBuilder
    private func introSections(_ sharing: SharedPlanService) -> some View {
        Section {
            Label { Text("Everyone sees the same daily number") } icon: { Image.app("circle.dashed") }
            Label { Text("Each payment shows who added it") } icon: { Image.app("person.2") }
            Label { Text("Kept in your iCloud. We can't see it.") } icon: { Image.app("lock.icloud") }
        }
        .font(.rowDetail)
        // Drawn icons and SF Symbols differ in width: one icon column keeps the text aligned,
        // and only the icons take the violet.
        .koppiLabelReservedIconWidth(28)
        .listItemTint(Palette.violetText)

        Section {
            TextField("Plan name", text: $planName)
                .limitLength($planName, to: TextLimit.name)
            TextField("Your name, as others see it", text: $displayName)
                .limitLength($displayName, to: TextLimit.name)
                .textContentType(.givenName)
        } footer: {
            Text("Payments from \(store.plan.start.formatted(.dateTime.day().month().locale(locale))) are shared. Your cards stay private; only payments in this plan are shared.")
        }

        Section {
            ShareLink(
                item: SharedPlanInvite(service: sharing, container: sharing.container, existingShare: nil, plan: store.plan, planName: planName),
                preview: SharePreview(planName, image: Image.app("person.2.circle"))
            ) {
                Label { Text("Invite someone") } icon: { Image.app("person.badge.plus") }
                    .font(.buttonLabel)
            }
            .disabled(planName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    @ViewBuilder
    private func activeSections(_ sharing: SharedPlanService) -> some View {
        Section("People") {
            TextField("Your name, as others see it", text: $displayName)
                .limitLength($displayName, to: TextLimit.name)
                .textContentType(.givenName)
            LabeledContent(displayName.isEmpty ? String(localized: "You") : displayName, value: sharing.isOwner ? String(localized: "Owner") : String(localized: "Member"))
            ForEach(sharing.otherParticipants, id: \.self) { participant in
                LabeledContent(name(of: participant), value: status(of: participant))
            }
            if sharing.isOwner, let share = sharing.share {
                ShareLink(
                    item: SharedPlanInvite(service: sharing, container: sharing.container, existingShare: share, plan: store.plan, planName: sharing.state?.planName ?? planName),
                    preview: SharePreview(sharing.state?.planName ?? planName, image: Image.app("person.2.circle"))
                ) {
                    Label { Text("Invite someone else") } icon: { Image.app("person.badge.plus") }
                }
            }
        }

        Section {
            LabeledContent("Payments from others", value: "\(store.sharedPaymentCount)")
            Button {
                Task { await store.syncSharedPlan() }
            } label: {
                HStack {
                    Label {
                        Text("Sync now")
                    } icon: {
                        Image.app("arrow.triangle.2.circlepath")
                            .symbolEffect(.rotate, isActive: sharing.isSyncing)
                            .respectsReduceMotionSymbolEffects()
                    }
                    Spacer()
                    if let synced = sharing.lastSynced, !sharing.isSyncing {
                        Text(synced, format: .relative(presentation: .named))
                            .foregroundStyle(Palette.iron)
                    }
                }
            }
            .disabled(sharing.isSyncing)
        } footer: {
            Text("The plan's limit and dates come from the owner. Limits apply to everyone's spending together.")
        }

        Section {
            Button(role: .destructive) {
                isStopConfirmationShown = true
            } label: {
                HStack {
                    Text(sharing.isOwner ? "Stop sharing" : "Leave this plan")
                    if isStopping {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(isStopping)
            .confirmationDialog(
                sharing.isOwner ? "Stop sharing this plan?" : "Leave this plan?",
                isPresented: $isStopConfirmationShown,
                titleVisibility: .visible
            ) {
                Button(sharing.isOwner ? "Stop sharing" : "Leave", role: .destructive) {
                    guard !isStopping else { return }
                    isStopping = true
                    Task {
                        await store.stopSharing()
                        isStopping = false
                    }
                }
            } message: {
                Text(sharing.isOwner
                     ? "Everyone else loses access. Your own payments stay on your iPhone."
                     : "Other people's payments are removed from your iPhone. Yours stay.")
            }
        }
    }

    private func name(of participant: CKShare.Participant) -> String {
        if let components = participant.userIdentity.nameComponents {
            let formatted = components.formatted(.name(style: .medium))
            if !formatted.isEmpty { return formatted }
        }
        return participant.userIdentity.lookupInfo?.emailAddress ?? String(localized: "Invited person")
    }

    private func status(of participant: CKShare.Participant) -> String {
        switch participant.acceptanceStatus {
        case .accepted: String(localized: "Joined")
        case .pending: String(localized: "Invited")
        case .removed: String(localized: "Removed")
        default: String(localized: "Unknown")
        }
    }
}
