import SwiftUI

/// Rare changes. A plain Form, as in Settings.app.
struct SettingsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @State private var isDeleteConfirmationShown = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan") {
                    LabeledContent("This period", value: store.plan.limit.formatted(locale: locale))
                    LabeledContent("Payday") {
                        Text(store.plan.end, format: .dateTime.weekday(.wide).day().month())
                    }
                    LabeledContent("Currency", value: store.currencyCode)
                }

                Section("Cards") {
                    ForEach(store.cards) { card in
                        LabeledContent(card.name, value: store.balance(of: card).formatted(locale: locale))
                    }
                }

                Section {
                    Button("Load the sample month", action: store.loadSample)
                    Button("Run onboarding again", action: restartOnboarding)
                } header: {
                    Text("Prototype")
                } footer: {
                    Text("The sample month is the spec's worked example: £2,000 plan, £700 spent, 3 bills, 13 days left.")
                }

                Section {
                    Button("Delete all data", role: .destructive) {
                        isDeleteConfirmationShown = true
                    }
                    .confirmationDialog("Delete all data?", isPresented: $isDeleteConfirmationShown, titleVisibility: .visible) {
                        Button("Delete all data", role: .destructive, action: deleteAll)
                    } message: {
                        Text("This removes every payment, bill and card from this iPhone.")
                    }
                }

                if let error = store.saveError {
                    Section("Couldn't save") {
                        Text(error)
                            .foregroundStyle(Palette.over)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm) { dismiss() }
                }
            }
        }
    }

    private func restartOnboarding() {
        dismiss()
        hasFinishedOnboarding = false
    }

    private func deleteAll() {
        store.deleteAll()
        dismiss()
        hasFinishedOnboarding = false
    }
}

#Preview {
    SettingsView()
        .environment(MoneyStore.sample())
}
