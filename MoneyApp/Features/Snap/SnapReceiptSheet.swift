import PhotosUI
import SwiftUI

/// Snap it: photo a receipt (or pick one), read it on device, check, save.
/// A total we're unsure of is orange with "Check this".
struct SnapReceiptSheet: View {
    let onFinish: @MainActor () -> Void
    @Environment(MoneyStore.self) private var store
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

    @FocusState private var isMerchantFocused: Bool
    @FocusState private var isTotalFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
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
            .navigationTitle("Snap it")
            .keyboardDoneButton { isMerchantFocused = false; isTotalFocused = false }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if reading != nil, !isReading {
                    PrimaryActionButton("Save payment", action: save)
                        .disabled((total ?? 0) <= 0)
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
            .task(id: photoItem) {
                guard let photoItem, let data = try? await photoItem.loadTransferable(type: Data.self) else { return }
                await read(data)
            }
            .haptic(.success, trigger: savedTicks)
            .haptic(.impact(weight: .light), trigger: reading)
        }
        .presentationDetents([.medium, .large])
    }

    private func read(_ data: Data) async {
        isReading = true
        failed = false
        defer { isReading = false }
        let digits = CurrencyInfo.fractionDigits(for: store.currencyCode)
        do {
            let result = try await ReceiptReader.read(imageData: data, fractionDigits: digits)
            guard result.total != nil || result.merchant != nil else {
                failed = true
                return
            }
            withAnimation(.appSmooth) {
                reading = result
                merchant = result.merchant ?? ""
                total = result.total.map { Money(minorUnits: $0, currencyCode: store.currencyCode).decimalValue }
                category = SpokenPaymentParser.guessCategory(for: merchant.lowercased())
                if category == .other { category = .groceries }
            }
        } catch {
            failed = true
        }
    }

    private func save() {
        guard let total, total > 0, let cardID = store.cards.first?.id else { return }
        let payment = Payment(
            amount: Money(major: total, currencyCode: store.currencyCode),
            category: category,
            cardID: cardID,
            note: merchant.trimmingCharacters(in: .whitespaces)
        )
        store.save(payment)
        savedTicks += 1
        dismiss()
        onFinish()
    }
}
