import PhotosUI
import SwiftUI

/// Snap it: photo a receipt (or pick one), read it on device, check, save.
/// A total we're unsure of is orange with "Check this".
struct SnapReceiptSheet: View {
    let onFinish: @MainActor () -> Void
    @Environment(MoneyStore.self) private var store
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var photoItem: PhotosPickerItem?
    @State private var isCameraPresented = false
    @State private var isReading = false
    @State private var reading: ReceiptReading?
    @State private var merchant = ""
    @State private var total: Decimal?
    @State private var category: SpendCategory = .groceries
    @State private var failed = false
    @State private var savedTicks = 0
    @State private var cardID: Card.ID?
    @State private var saveFailure: String?

    @FocusState private var isMerchantFocused: Bool
    @FocusState private var isTotalFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if !purchases.isPro {
                    Section {
                        NavigationLink { ProPlansView() } label: { Text("Unlock Snap with Pro") }
                    }
                } else {
                Section {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { isCameraPresented = true } label: { Label { Text("Take a photo") } icon: { Image.app("camera") } }
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Choose a photo or screenshot", systemImage: "photo")
                    }
                } footer: {
                    Text("Receipts are read on your iPhone. Nothing is uploaded.")
                }

                if store.cards.count > 1 {
                    Section {
                        Picker("Pay with", selection: $cardID) {
                            ForEach(store.cards) { card in
                                Text("\(card.name) · \(card.currencyCode)").tag(Optional(card.id))
                            }
                        }
                        .disabled(isReading)
                    }
                }

                if isReading {
                    Section {
                        Label {
                            Text("Reading your receipt…")
                        } icon: {
                            Image.app("doc.text.viewfinder")
                                .foregroundStyle(Palette.violetText)
                                .symbolEffect(.pulse, isActive: isReading)
                        }
                    }
                } else if failed {
                    Section {
                        Label("I couldn't read that. Try a flatter, brighter photo, or type it.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.careText)
                    }
                } else if let reading {
                    Section("What we read") {
                        TextField("Shop", text: $merchant)
                            .limitLength($merchant, to: TextLimit.name)
                            .focused($isMerchantFocused)
                        HStack {
                            TextField("Total", value: $total, format: .number)
                                .keyboardType(.decimalPad)
                                .focused($isTotalFocused)
                            if !reading.isTotalConfident {
                                Text("Check this")
                                    .font(.caption)
                                    .foregroundStyle(Palette.careText)
                            }
                        }
                        .listRowBackground(reading.isTotalConfident ? nil : Palette.care.opacity(0.12))
                        Picker("What for", selection: $category) {
                            ForEach(SpendCategory.spending) { category in
                                Label(category.title, systemImage: category.systemImage).tag(category)
                            }
                        }
                    }
                }
                }
            }
            .navigationTitle("Snap it")
            .keyboardDoneButton { isMerchantFocused = false; isTotalFocused = false }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if purchases.isPro, reading != nil, !isReading {
                    PrimaryActionButton("Save payment", isEnabled: checkedTotal != nil && selectedCard != nil && !store.isWriteBlocked, action: save)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                }
            }
            .fullScreenCover(isPresented: $isCameraPresented) {
                CameraPicker { data in
                    Task { await read(data) }
                }
                .ignoresSafeArea()
            }
            .task {
                await purchases.refreshEntitlements()
                if cardID == nil { cardID = store.defaultCard?.id }
            }
            .alert("Couldn't save payment", isPresented: Binding(get: { saveFailure != nil }, set: { if !$0 { saveFailure = nil } })) {
                Button("OK", role: .cancel) { saveFailure = nil }
            } message: {
                Text(saveFailure ?? "")
            }
            .task(id: photoItem) {
                guard let photoItem, let data = try? await photoItem.loadTransferable(type: Data.self) else { return }
                await read(data)
            }
            .haptic(.success, trigger: savedTicks)
            .haptic(.impact(weight: .light), trigger: reading)
        }
        .presentationDetents([.medium, .large])
    }

    private var selectedCard: Card? {
        if let cardID { return store.card(id: cardID) }
        return store.defaultCard
    }

    private var currencyCode: String {
        selectedCard?.currencyCode ?? store.defaultCard?.currencyCode ?? store.currencyCode
    }

    private var checkedTotal: Money? {
        guard let total, let money = Money.checked(major: total, currencyCode: currencyCode), money.minorUnits > 0 else { return nil }
        return money
    }

    private func read(_ data: Data) async {
        isReading = true
        failed = false
        defer { isReading = false }
        let code = currencyCode
        let digits = CurrencyInfo.fractionDigits(for: code)
        do {
            let result = try await ReceiptReader.read(imageData: data, fractionDigits: digits)
            guard await PurchaseManager.hasActiveProEntitlement() else { throw ProAccessError.subscriptionRequired }
            guard result.total != nil || result.merchant != nil else {
                failed = true
                return
            }
            withAnimation(.appSmooth) {
                reading = result
                merchant = result.merchant ?? ""
                total = result.total.map { Money(minorUnits: $0, currencyCode: code).decimalValue }
                category = SpokenPaymentParser.guessCategory(for: merchant.lowercased())
                if category == .other { category = .groceries }
            }
        } catch is ProAccessError {
            await purchases.refreshEntitlements()
            reading = nil
        } catch {
            failed = true
        }
    }

    private func save() {
        Task { await saveIfEntitled() }
    }

    private func saveIfEntitled() async {
        guard await PurchaseManager.hasActiveProEntitlement() else {
            await purchases.refreshEntitlements()
            reading = nil
            return
        }
        guard let amount = checkedTotal, let cardID = selectedCard?.id else { return }
        let payment = Payment(
            amount: amount,
            category: category,
            cardID: cardID,
            note: merchant.trimmingCharacters(in: .whitespaces),
            date: store.now
        )
        guard store.save(payment) else {
            saveFailure = store.saveProblem.map { String(localized: $0.message) } ?? String(localized: "Check the card and amount, then try again.")
            return
        }
        savedTicks += 1
        dismiss()
        onFinish()
    }
}
