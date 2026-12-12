import AppIntents
import StoreKit
import SwiftUI

/// Account shortcuts and cards, then grouped preferences, privacy, membership and data.
struct SettingsView: View {
    @Environment(MoneyStore.self) private var store
    @AppStorage("today.maskBalances") private var maskBalances = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @State private var isDeleteConfirmationShown = false
    /// The one sheet Settings shows over itself, if any.
    @State private var sheet: SettingsSheet?
    @State private var destination: SettingsDestination?
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .auto
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system
    @Environment(\.openURL) private var openURL
    @Environment(PurchaseManager.self) private var purchases
    @Environment(AppLock.self) private var appLock: AppLock?

    /// Pushed on Today as a full page: the system back button and an inline large
    /// title share one row (the board's "Settings 1"), and the tab bar is hidden.
    var body: some View {
        Form {
            if let error = store.saveError {
                Section("Couldn't save") {
                    Text(error)
                        .foregroundStyle(Palette.over)
                }
            }
            Section {
                SettingsPlanCard(
                    onToday: { dismiss() },
                    onCurrency: { destination = .currency },
                    onMembership: { destination = .membership }
                )
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
            } header: {
                // Section headers are outside the inset-grouped row's outer corner mask.
                // Keep the tiles' own continuous corners, and retain grid reordering.
                VStack(alignment: .leading, spacing: 8) {
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout())
                    layout {
                        SettingsHeader("Cards", leadingAdjustment: 0)
                        if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                        // Today's "+ Card" pill. The plain Label picked up the settings rows'
                        // icon-tile style, leaving a black + in a grey box apart from its word.
                        Button { sheet = .card(.new) } label: {
                            Label {
                                 Text(ProFeature.additionalCards.allows(isPro: purchases.isPro, cardCount: store.cards.count) ? "Card" : "Card · Pro")
                             } icon: {
                                 Image.app(ProFeature.additionalCards.allows(isPro: purchases.isPro, cardCount: store.cards.count) ? "plus" : "lock")
                             }
                                .labelStyle(.titleAndIcon)
                                .fixedSize(horizontal: true, vertical: false)
                                .font(.medeo(15, weight: .semibold, relativeTo: .subheadline))
                                .foregroundStyle(Palette.violetText)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(Palette.lavender, in: .capsule)
                                .frame(minHeight: Metrics.minTapTarget)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressableAction)
                        .textCase(nil)
                        .accessibilityLabel(Text(ProFeature.additionalCards.allows(isPro: purchases.isPro, cardCount: store.cards.count) ? "New card" : "New card · Pro"))
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 1 : 3), spacing: 8) {
                        if #available(iOS 27.0, *) {
                            ForEach(store.activeCards) { card in
                                Button {
                                    sheet = .card(.edit(card))
                                } label: {
                                    SettingsCardTile(card: card, balance: store.balance(of: card))
                                }
                                .buttonStyle(.cardPressable)
                            }
                            .reorderable()
                        } else {
                            ForEach(store.activeCards) { card in
                                Button {
                                    sheet = .card(.edit(card))
                                } label: {
                                    SettingsCardTile(card: card, balance: store.balance(of: card))
                                }
                                .buttonStyle(.cardPressable)
                            }
                        }
                    }
                    .textCase(nil)
                }
            } footer: {
                Text("Tap a card to rename it, change its colour or currency.")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            if !store.archivedCards.isEmpty {
                Section {
                    ForEach(store.archivedCards) { card in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(card.name)
                                    .font(.rowTitle)
                                Text(maskBalances ? "••••••" : store.balance(of: card).formatted(locale: locale))
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.iron)
                                    .accessibilityLabel(maskBalances ? Text("Hidden") : Text(store.balance(of: card).formatted(locale: locale)))
                            }
                            Spacer()
                            Button("Restore") {
                                _ = store.restoreCard(id: card.id)
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: Metrics.minTapTarget)
                            .accessibilityLabel(Text("Restore \(card.name)"))
                        }
                    }
                } header: {
                    SettingsHeader("Archived cards")
                } footer: {
                    Text("Archived cards keep their historical transactions and balances but are excluded from new transactions.")
                }
            }

            Section {
                if dynamicTypeSize.isAccessibilitySize {
                    stackedAppearanceRow
                } else {
                    // Longer languages don't fit beside the picker on every iPhone.
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            appearanceLabel.fixedSize()
                            Spacer(minLength: 8)
                            appearancePicker.fixedSize(horizontal: true, vertical: false)
                        }
                        stackedAppearanceRow
                    }
                }
                Toggle(isOn: $hapticsEnabled) {
                    Label { Text("Haptics") } icon: { Image.app("waveform.path") }
                        .labelStyle(.settingsRow)
                }
                Picker(selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    Label { Text("Language") } icon: { Image.app("globe") }
                        .labelStyle(.settingsRow)
                }
                .frame(minHeight: Metrics.minTapTarget)
                VoiceLanguagePicker()
            } header: {
                SettingsHeader("Preferences")
            } footer: {
                Text("App language does not change your currency or regional number format. Widgets and Siri shortcuts follow the system language in iOS Settings.")
            }

            RemindersSection()

            Section {
                Button {
                    sheet = .plan
                } label: {
                    SettingsValueRow(
                        icon: "calendar",
                        title: "Edit plan",
                        value: store.plan.end.formatted(.dateTime.weekday(.wide).day().month().locale(locale)),
                        showsChevron: true
                    )
                }
                .buttonStyle(.pressableAction)
                SettingsValueRow(icon: "banknote", title: "This cycle", value: maskBalances ? "••••••" : store.plan.limit.formatted(locale: locale))
                NavigationLink {
                    CategoriesSettingsView()
                } label: {
                    Label { Text("Categories") } icon: { Image.app("tag") }
                        .labelStyle(.settingsRow)
                        .frame(minHeight: Metrics.minTapTarget)
                }
                NavigationLink {
                    SettingsCurrencyView().nativeInteractivePop()
                } label: {
                    SettingsValueRow(icon: "dollarsign.circle", title: "Currency & exchange rates", value: store.currencyCode)
                        .frame(minHeight: Metrics.minTapTarget)
                }
            } header: {
                SettingsHeader("Financial settings")
            }
            .labelStyle(.settingsRow)

            Section {
                NavigationLink {
                    SettingsApplePayView().nativeInteractivePop()
                } label: {
                    if ProFeature.applePayCapture.allows(isPro: purchases.isPro) {
                        Label { Text("Apple Pay capture") } icon: { Image.app("bolt") }
                            .labelStyle(.settingsRow)
                            .frame(minHeight: Metrics.minTapTarget)
                    } else {
                        Label {
                            let layout = dynamicTypeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                : AnyLayout(HStackLayout(spacing: 6))
                            layout {
                                Text("Apple Pay capture")
                                Text("Pro")
                                    .font(.caption)
                                    .foregroundStyle(Palette.violetText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Palette.lavender, in: .capsule)
                            }
                        } icon: { Image.app("lock") }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                }
                .listRowBackground(Palette.paper)
                .listRowInsets(EdgeInsets(top: Metrics.groupedVertical, leading: Metrics.groupedHorizontal, bottom: Metrics.groupedVertical, trailing: Metrics.groupedHorizontal))
                NavigationLink {
                    ProFeatureGate(feature: .applePayCapture) {
                        BankAlertSetupGuide()
                    }
                } label: {
                    if ProFeature.applePayCapture.allows(isPro: purchases.isPro) {
                        Label { Text("Bank alerts") } icon: { Image.app("bell") }
                            .labelStyle(.settingsRow)
                            .frame(minHeight: Metrics.minTapTarget)
                    } else {
                        Label {
                            let layout = dynamicTypeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                : AnyLayout(HStackLayout(spacing: 6))
                            layout {
                                Text("Bank alerts")
                                Text("Pro")
                                    .font(.caption)
                                    .foregroundStyle(Palette.violetText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Palette.lavender, in: .capsule)
                            }
                        } icon: { Image.app("lock") }
                        .frame(minHeight: Metrics.minTapTarget)
                    }
                }
                NavigationLink {
                    MerchantRulesView().nativeInteractivePop()
                } label: {
                    Label { Text("Transaction rules") } icon: { Image.app("list.bullet.rectangle") }
                        .labelStyle(.settingsRow)
                        .frame(minHeight: Metrics.minTapTarget)
                }
            } header: {
                SettingsHeader("Transaction capture")
            }

            if let appLock {
                AppLockSettingsSection(lock: appLock)
            } else {
                Section {
                    Toggle(isOn: $maskBalances) {
                        Label { Text("Hide balances") } icon: { Image.app("eye.slash") }
                    }
                } header: {
                    SettingsHeader("Privacy & security")
                }
            }

            SubscriptionSection()
                .task { await purchases.refreshEntitlements() }

            Section {
                LabeledContent {
                    Text("Coming soon").foregroundStyle(Palette.iron)
                } label: {
                    Label { Text("Cross-device sync") } icon: { Image.app("icloud") }
                }
                .frame(minHeight: Metrics.minTapTarget)
                NavigationLink {
                    SettingsTransferView().nativeInteractivePop()
                } label: {
                    Label { Text("Import & export") } icon: { Image.app("arrow.up.arrow.down") }
                        .frame(minHeight: Metrics.minTapTarget)
                }
                NavigationLink {
                    LocalBackupView().nativeInteractivePop()
                } label: {
                    Label { Text("Local backup & restore") } icon: { Image.app("externaldrive") }
                        .frame(minHeight: Metrics.minTapTarget)
                }
                NavigationLink {
                    PendingWidgetRequestsView().nativeInteractivePop()
                } label: {
                    Label { Text("Pending widget requests") } icon: { Image.app("tray") }
                        .frame(minHeight: Metrics.minTapTarget)
                }
            } header: {
                SettingsHeader("Data management")
            }
            .labelStyle(.settingsRow)
            .tint(Palette.ink)

            Section {
                Button {
                    hasSeenTour = false
                    dismiss()
                } label: {
                    Label { Text("Show the app tour again") } icon: { Image.app("sparkles") }
                }
                if let url = LegalLinks.writeReview {
                    Button { openURL(url) } label: {
                        Label { Text("Rate Koppi") } icon: { Image.app("star") }
                    }
                }
                NavigationLink {
                    LegalDocumentView(document: .privacy)
                } label: {
                    Label { Text("Privacy policy") } icon: { Image.app("lock") }
                }
                NavigationLink {
                    LegalDocumentView(document: .terms)
                } label: {
                    Label { Text("Terms of Use") } icon: { Image.app("doc.text") }
                }
                NavigationLink {
                    LegalDocumentView(document: .support)
                } label: {
                    Label { Text("Help & Support") } icon: { Image.app("questionmark.circle") }
                }
            } header: {
                SettingsHeader("Help & About")
            }
            .tint(Palette.ink)

            #if DEBUG
            Section {
                NavigationLink { MotionLab() } label: { Text("Motion Lab") }
                Button("Load the sample month", action: store.loadSample)
                Button("Run onboarding again", action: restartOnboarding)
            } header: {
                SettingsHeader("Prototype")
            } footer: {
                Text("The sample month is the spec's worked example: £2,000 plan, £700 spent, 3 bills, 13 days left.")
            }
            #endif

            Section {
                Button(role: .destructive) {
                    isDeleteConfirmationShown = true
                } label: {
                    Label { Text("Delete all data") } icon: { Image.app("trash") }
                        .labelStyle(SettingsRowLabelStyle(tile: Palette.over.opacity(0.12), tint: Palette.over))
                }
                .holdToConfirm(.deleteAllData, isPresented: $isDeleteConfirmationShown) {
                    try store.deleteAll(resetOnboarding: false)
                } onFinish: {
                    finishDeleteAll()
                }
            }

            Section {
            } footer: {
                Text(versionText)
                    .frame(maxWidth: .infinity)
            }

        }
        .modifier(SettingsCardsReorderModifier(store: store))
        .labelStyle(.settingsRow)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .softTopEdge()
        .navigationTitle("Settings")
        .toolbarTitleDisplayMode(.inlineLarge)
        .navigationDestination(item: $destination) { destination in
            switch destination {
            case .currency:
                SettingsCurrencyView().nativeInteractivePop()
            case .membership:
                if purchases.isPro {
                    SettingsMembershipView().nativeInteractivePop()
                } else {
                    ProPlansView().nativeInteractivePop()
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            FinanceRevealGate {
                switch sheet {
                case .card(let target):
                    CardEditorSheet(card: target.card, defaultCurrency: store.currencyCode)
                case .plan:
                    EditPlanSheet(plan: store.plan)
                }
            }
        }
    }

    /// "Koppi 1.0 (27)"
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "Koppi \(version) (\(build))"
    }

    private var stackedAppearanceRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            appearanceLabel
            appearancePicker
        }
    }

    private var appearanceLabel: some View {
        Label { Text("Appearance") } icon: { Image.app("circle.lefthalf.filled") }
    }

    private var appearancePicker: some View {
        Picker("Appearance", selection: $appearance) {
            ForEach(Appearance.allCases) { option in
                Text(option.title).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel(Text("Appearance"))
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

private enum SettingsDestination: Hashable {
    case currency, membership
}

/// Keeps both existing Apple Pay components intact on their dedicated Settings page.
private struct SettingsApplePayView: View {
    var body: some View {
        ProFeatureGate(feature: .applePayCapture) {
            Form {
                Section {
                    CatchApplePayCard()
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                    NavigationLink {
                        ShortcutsSetupGuide().nativeInteractivePop()
                    } label: {
                        Label { Text("Shortcuts setup guide") } icon: { Image.app("bolt") }
                            .labelStyle(.settingsRow)
                            .frame(minHeight: Metrics.minTapTarget)
                    }
                }
                .listRowBackground(Palette.paper)
                .listRowInsets(EdgeInsets(top: Metrics.groupedVertical, leading: Metrics.groupedHorizontal, bottom: Metrics.groupedVertical, trailing: Metrics.groupedHorizontal))
            }
            .labelStyle(.settingsRow)
            .scrollContentBackground(.hidden)
            .background(Palette.ground)
            .softTopEdge()
            .navigationTitle("Apple Pay capture")
            .toolbarTitleDisplayMode(.inlineLarge)
        }
    }
}

private struct SettingsCurrencyView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    var body: some View {
        Form {
            Section {
                SettingsValueRow(icon: "dollarsign.circle", title: "Main currency", value: locale.localizedString(forCurrencyCode: store.currencyCode) ?? store.currencyCode)
                if let rates = store.rates {
                    SettingsValueRow(icon: "clock", title: "Rates updated", value: rates.updatedAt.formatted(.relative(presentation: .named).locale(locale)))
                }
                if store.needsRates {
                    if store.rates == nil {
                        Text("Exchange rates unavailable. Foreign-currency totals may be incomplete.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.careText)
                    } else if store.rates?.isStale(at: store.now) == true {
                        Text("Using last known exchange rates. Converted totals are estimates.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.careText)
                    }
                    if store.exchangeRateRefreshFailed {
                        Text("Could not refresh exchange rates. Your saved transactions are unchanged.")
                            .font(.rowDetail)
                            .foregroundStyle(Palette.careText)
                    }
                }
                Button {
                    guard !store.isRefreshingExchangeRates else { return }
                    Task {
                        if !(await store.refreshRates(force: true)) && !store.isRefreshingExchangeRates {
                            store.post(.ratesFailed)
                        }
                    }
                } label: {
                    Label {
                        Text("Update rates now")
                    } icon: {
                        Image.app("arrow.clockwise")
                            .symbolEffect(.rotate, isActive: store.isRefreshingExchangeRates)
                            .respectsReduceMotionSymbolEffects()
                    }
                }
                .disabled(store.isRefreshingExchangeRates)
                if let attribution = ExchangeRateService.attributionURL {
                    Link("Rates by Exchange Rate API", destination: attribution)
                        .font(.footnote)
                }
            } header: {
                SettingsHeader("Currency & exchange rates")
            } footer: {
                Text("This cycle is worked out from the cards you live on, so money arriving before payday raises it. Cards in other currencies are added at today's rate, and each payment keeps the rate from the day it was saved.")
            }
        }
        .labelStyle(.settingsRow)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .softTopEdge()
        .navigationTitle("Currency & exchange rates")
        .toolbarTitleDisplayMode(.inlineLarge)
    }
}

private struct SettingsTransferView: View {
    @Environment(MoneyStore.self) private var store
    @State private var isImportPresented = false

    var body: some View {
        Form {
            Section {
                ShareLink(
                    item: PaymentsCSVFile(payments: store.payments, cards: store.cards, customCategories: store.customCategories),
                    preview: SharePreview("Payments.csv", image: Image.app("tablecells"))
                ) {
                    Label { Text("Export to a spreadsheet") } icon: { Image.app("square.and.arrow.up") }
                }
                .disabled(store.payments.isEmpty)
                Button {
                    isImportPresented = true
                } label: {
                    Label { Text("Import from a bank or another app") } icon: { Image.app("square.and.arrow.down") }
                }
            } footer: {
                Text("Export opens in Numbers, Excel or Google Sheets. Import skips payments you already have.")
            }
        }
        .labelStyle(.settingsRow)
        .tint(Palette.ink)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .softTopEdge()
        .navigationTitle("Import & export")
        .toolbarTitleDisplayMode(.inlineLarge)
        .sheet(isPresented: $isImportPresented) {
            FinanceRevealGate { ImportSheet() }
        }
    }
}

private struct SettingsMembershipView: View {
    @Environment(PurchaseManager.self) private var purchases

    var body: some View {
        Form {
            SubscriptionSection()
        }
        .labelStyle(.settingsRow)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .softTopEdge()
        .navigationTitle("Membership")
        .toolbarTitleDisplayMode(.inlineLarge)
        .task { await purchases.refreshEntitlements() }
    }
}

private enum SettingsSheet: Identifiable {
    case card(CardEditorTarget)
    case plan

    var id: String {
        switch self {
        case .card(let target): "card-\(target.id)"
        case .plan: "plan"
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
        failureMessage: "Couldn't finish deleting. Please try again.",
        caution: "This can't be undone."
    ) }
}

private struct SettingsCardsReorderModifier: ViewModifier {
    let store: MoneyStore

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.reorderContainer(for: Card.self) { change in
                change.apply(to: &store.cards)
                store.save()
            }
        } else {
            content
        }
    }
}

#Preview {
    SettingsView()
        .environment(MoneyStore.sample())
        .environment(PurchaseManager())
}
