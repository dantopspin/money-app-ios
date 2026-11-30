import AppIntents
import SwiftUI

/// Rare changes. Cards first (the thing you edit most here), then catching Apple Pay,
/// then grouped lists as in Settings.app, each row with its icon on a tile.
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
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(store.cards) { card in
                            Button {
                                sheet = .card(.edit(card))
                            } label: {
                                SettingsCardTile(card: card, balance: store.balance(of: card))
                            }
                            .buttonStyle(.pressable)
                        }
                        .reorderable()
                    }
                } header: {
                    HStack {
                        Text("Cards")
                        Spacer()
                        Button { sheet = .card(.new) } label: {
                            Label { Text("Card") } icon: { Image.app("plus") }
                        }
                        .font(.rowDetail.weight(.semibold))
                        .textCase(nil)
                        .tint(Palette.violetText)
                    }
                } footer: {
                    Text("Tap a card to rename it, change its colour or currency.")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    CatchApplePayCard()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    LabeledContent {
                        Text(store.plan.limit.formatted(locale: locale))
                    } label: {
                        Label { Text("This period") } icon: { Image.app("banknote") }
                    }
                    LabeledContent {
                        Text(store.plan.end, format: .dateTime.weekday(.wide).day().month())
                    } label: {
                        Label { Text("Payday") } icon: { Image.app("calendar") }
                    }
                    LabeledContent {
                        Text(store.currencyCode)
                    } label: {
                        Label { Text("Main currency") } icon: { Image.app("dollarsign.circle") }
                    }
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
                    Text("Your plan")
                } footer: {
                    Text("Cards in other currencies are added at today's rate. Each payment keeps the rate from the day it was saved.")
                }
                .labelStyle(.settingsRow)

                RemindersSection()

                Section("Feel") {
                    Toggle(isOn: $hapticsEnabled) {
                        Label { Text("Haptics") } icon: { Image.app("iphone.radiowaves.left.and.right") }
                    }
                    VoiceLanguagePicker()
                }
                .labelStyle(.settingsRow)

                Section {
                    ShortcutsLink()
                    ShareLink(
                        item: PaymentsCSVFile(payments: store.payments, cards: store.cards),
                        preview: SharePreview("Payments.csv", image: Image.app("tablecells"))
                    ) {
                        Label { Text("Export to a spreadsheet") } icon: { Image.app("square.and.arrow.up") }
                    }
                    .disabled(store.payments.isEmpty)
                    Button {
                        sheet = .importFile
                    } label: {
                        Label { Text("Import from a bank or another app") } icon: { Image.app("square.and.arrow.down") }
                    }
                } header: {
                    Text("Shortcuts and data")
                } footer: {
                    Text("Export opens in Numbers, Excel or Google Sheets. Import skips payments you already have.")
                }
                .labelStyle(.settingsRow)
                .tint(Palette.ink)

                SubscriptionSection()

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
