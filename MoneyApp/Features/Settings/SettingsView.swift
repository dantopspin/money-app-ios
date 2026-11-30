import AppIntents
import SwiftUI

/// Rare changes. A plain Form, as in Settings.app.
struct SettingsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @State private var isDeleteConfirmationShown = false
    /// The one sheet Settings shows over itself, if any.
    @State private var sheet: SettingsSheet?
    @State private var isRefreshingRates = false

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
                        Button {
                            sheet = .card(.edit(card))
                        } label: {
                            LabeledContent {
                                Text(store.balance(of: card).formatted(locale: locale))
                            } label: {
                                Label {
                                    Text(card.name)
                                } icon: {
                                    RoundedRectangle(cornerRadius: Metrics.swatchRadius)
                                        .fill(card.tint.background)
                                        .frame(width: 24, height: 16)
                                }
                            }
                        }
                        .tint(Palette.ink)
                    }
                    .reorderable()
                    Button("Add a card", systemImage: "plus") { sheet = .card(.new) }
                }

                Section {
                    ShareLink(
                        item: PaymentsCSVFile(payments: store.payments, cards: store.cards),
                        preview: SharePreview("Payments.csv", image: Image.app("tablecells"))
                    ) {
                        Label("Export payments (CSV)", systemImage: "square.and.arrow.up")
                    }
                    .disabled(store.payments.isEmpty)
                    Button {
                        sheet = .importFile
                    } label: {
                        Label { Text("Import from a bank or another app") } icon: { Image.app("square.and.arrow.down") }
                    }
                } header: {
                    Text("Your data")
                } footer: {
                    Text("Export opens in Numbers, Excel or Google Sheets. Import skips payments you already have.")
                }

                SubscriptionSection()

                Section {
                    LabeledContent("Main currency", value: store.currencyCode)
                    if let rates = store.rates {
                        LabeledContent("Rates updated") {
                            Text(rates.updatedAt, format: .relative(presentation: .named))
                        }
                    }
                    Button {
                        Task {
                            isRefreshingRates = true
                            await store.refreshRates(force: true)
                            isRefreshingRates = false
                        }
                    } label: {
                        Label {
                            Text("Update rates now")
                        } icon: {
                            Image.app("arrow.clockwise")
                                .symbolEffect(.rotate, isActive: isRefreshingRates)
                        }
                    }
                    .disabled(isRefreshingRates)
                    if let attribution = ExchangeRateService.attributionURL {
                        Link("Rates by Exchange Rate API", destination: attribution)
                            .font(.footnote)
                    }
                } header: {
                    Text("Currencies")
                } footer: {
                    Text("Cards in other currencies are added at today's rate. Each payment keeps the rate from the day it was saved.")
                }

                RemindersSection()

                Section("Haptics and voice") {
                    Toggle("Haptics", isOn: $hapticsEnabled)
                    VoiceLanguagePicker()
                }

                Section {
                    ShortcutsLink()
                } header: {
                    Text("Siri and Shortcuts")
                } footer: {
                    Text("Say \"How much can I spend today\" or \"Log a payment\". To catch Apple Pay: Shortcuts → Automation → Transaction, then add \"Catch an Apple Pay payment\" with Amount and Merchant.")
                }

                Section {
                    Button {
                        hasSeenTour = false
                        dismiss()
                    } label: {
                        Label { Text("Show the app tour again") } icon: { Image.app("sparkles") }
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
                    .holdToConfirm(.deleteAllData, isPresented: $isDeleteConfirmationShown) {
                        try store.deleteAll()
                    } onFinish: {
                        finishDeleteAll()
                    }
                }

                if let error = store.saveError {
                    Section("Couldn't save") {
                        Text(error)
                            .foregroundStyle(Palette.over)
                    }
                }
            }
            .reorderContainer(for: Card.self) { change in
                change.apply(to: &store.cards)
                store.save()
            }
            .softTopEdge()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .card(let target):
                    CardEditorSheet(card: target.card, defaultCurrency: store.currencyCode)
                case .importFile:
                    ImportSheet()
                }
            }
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

    private func finishDeleteAll() {
        dismiss()
        hasFinishedOnboarding = false
    }
}

private enum SettingsSheet: Identifiable {
    case card(CardEditorTarget)
    case importFile

    var id: String {
        switch self {
        case .card(let target): "card-\(target.id)"
        case .importFile: "import"
        }
    }
}

private extension HoldToConfirm {
    static var deleteAllData: HoldToConfirm { HoldToConfirm(
        symbol: "trash",
        title: "Delete all data?",
        message: "Every payment, bill and card on this iPhone will be removed.",
        holdLabel: "Hold to delete",
        workingLabel: "Deleting…",
        doneLabel: "Deleted",
        failureMessage: "Couldn't delete. Nothing was removed. Try again.",
        caution: "This can't be undone."
    ) }
}

#Preview {
    SettingsView()
        .environment(MoneyStore.sample())
        .environment(PurchaseManager())
}
