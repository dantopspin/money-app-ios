import AVFoundation
import PhotosUI
import UIKit
import SwiftUI

/// Snap it: photo a receipt (or pick one), read it on device, check, save.
/// A total we're unsure of is orange with "Check this".
struct SnapReceiptSheet: View {
    let onFinish: @MainActor () -> Void
    @Environment(MoneyStore.self) private var store
    @Environment(PurchaseManager.self) private var purchases
    @Environment(AppRouter.self) private var router: AppRouter?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var photoItem: PhotosPickerItem?
    @State private var isCameraPresented = false
    @State private var scanState = ReceiptScanState.idle
    private var isReading: Bool { scanState.isReading }
    private var reading: ReceiptReading? { scanState.reading }
    private var failed: Bool { scanState == .failed }
    @State private var scanTask: Task<Void, Never>?
    @State private var saveTask: Task<Void, Never>?
    private enum SnapAlert: Identifiable {
        case cameraDenied
        case cameraRestricted
        case saveFailed(String)

        var id: String {
            switch self {
            case .cameraDenied: "cameraDenied"
            case .cameraRestricted: "cameraRestricted"
            case .saveFailed(let msg): "saveFailed.\(msg)"
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .cameraDenied: "Camera access is off"
            case .cameraRestricted: "Camera unavailable"
            case .saveFailed: "Couldn't save payment"
            }
        }
    }

    @State private var scanGeneration = UUID()
    @State private var alert: SnapAlert?
    @Environment(\.openURL) private var openURL
    @State private var merchant = ""
    @State private var total: Decimal?
    @State private var date: Date = .now
    @State private var hasSelectedDate = false
    @State private var category: SpendCategory = .groceries
    @State private var savedTicks = 0
    @State private var cardID: Card.ID?
    @State private var isSaving = false
    @State private var reviewedAmount = false
    @State private var reviewedDate = false
    @State private var scannedImageData: Data?
    @State private var duplicateConfirmed = false

    @FocusState private var isMerchantFocused: Bool
    @FocusState private var isTotalFocused: Bool

    var body: some View {
        NavigationStack {
            ProFeatureGate(feature: .receipt) {
            Form {
                Section {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { requestCamera() } label: { Label { Text("Take a photo") } icon: { Image.app("camera") } }
                            .disabled(isReading || isSaving)
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Choose a photo or screenshot", systemImage: "photo")
                    }
                    .disabled(isReading || isSaving)
                } footer: {
                    Text("Receipts are read on your iPhone. Nothing is uploaded.")
                }

                if store.activeCards.count > 1 {
                    Section {
                        Picker("Pay with", selection: $cardID) {
                            ForEach(store.activeCards) { card in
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
                                .respectsReduceMotionSymbolEffects()
                        }
                    }
                } else if failed {
                    Section {
                        Label("I couldn't read that. Try a flatter, brighter photo, or type it.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.careText)
                        Button {
                            openManualEntry()
                        } label: {
                            Label { Text("Enter manually") } icon: { Image.app("keyboard") }
                                .frame(minHeight: Metrics.minTapTarget)
                        }
                        .disabled(isSaving || store.isWriteBlocked)
                    }
                } else if let reading {
                    Section("What we read") {
                        TextField("Shop", text: $merchant)
                            .limitLength($merchant, to: TextLimit.name)
                            .focused($isMerchantFocused)
                        HStack {
                            TextField("Total (\(currencyCode))", value: $total, format: .number)
                                .keyboardType(CurrencyInfo.fractionDigits(for: currencyCode) == 0 ? .numberPad : .decimalPad)
                                .focused($isTotalFocused)
                            if !reading.isTotalConfident || currencyNeedsReview {
                                Text("Check this")
                                    .font(.caption)
                                    .foregroundStyle(Palette.careText)
                            }
                        }
                        .listRowBackground(reading.isTotalConfident ? nil : Palette.care.opacity(0.12))
                        if let code = reading.currencyCode, code != currencyCode {
                            Text("Receipt currency: \(code). Choose a matching card or enter the amount actually charged in \(currencyCode).")
                                .font(.rowDetail)
                                .foregroundStyle(Palette.careText)
                        } else if reading.currencyIsAmbiguous {
                            Text("Receipt currency is unclear. Check the card and amount.")
                                .font(.rowDetail)
                                .foregroundStyle(Palette.careText)
                        }
                        if !reading.isTotalConfident || currencyNeedsReview {
                            Toggle("I checked the amount and currency", isOn: $reviewedAmount)
                        }
                        DatePicker("When", selection: Binding(get: { date }, set: { date = $0; hasSelectedDate = true; reviewedDate = false }), in: ...store.now, displayedComponents: .date)
                        if reading.dateIsAmbiguous {
                            Toggle("I checked the receipt date", isOn: $reviewedDate)
                        }
                        if possibleDuplicate {
                            Toggle("Save anyway — possible duplicate", isOn: $duplicateConfirmed)
                                .foregroundStyle(Palette.careText)
                        }
                        Picker("What for", selection: $category) {
                            ForEach(store.categories(isIncome: false)) { category in
                                Label { Text(store.categoryName(category)) } icon: { Image.app(store.categorySymbol(category)) }
                                    .tag(category)
                            }
                        }
                    }
                }
            }
            .koppiScrollSurface(.modalForm())
            .navigationTitle("Snap it")
            .keyboardDoneButton { isMerchantFocused = false; isTotalFocused = false }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .koppiSafeAreaBar(edge: .bottom) {
                if purchases.isPro, reading != nil, !isReading {
                    PrimaryActionButton("Save payment", isEnabled: canSaveReceipt && !isSaving, action: save)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                }
            }
            .fullScreenCover(isPresented: $isCameraPresented) {
                CameraPicker { data in
                    beginScan { data }
                }
                .ignoresSafeArea()
            }
            .task {
                if !hasSelectedDate { date = store.refreshTransactionClock() }
                await purchases.refreshEntitlements()
                if cardID == nil { cardID = store.defaultCard?.id }
            }
            .alert(
                alert?.title ?? "",
                isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } }),
                presenting: alert
            ) { current in
                switch current {
                case .cameraDenied:
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    Button("Cancel", role: .cancel) {}
                case .cameraRestricted, .saveFailed:
                    Button("OK", role: .cancel) {}
                }
            } message: { current in
                switch current {
                case .cameraDenied:
                    Text("Turn on camera access in Settings, or choose a receipt photo from your library instead.")
                case .cameraRestricted:
                    Text("Camera access is restricted on this device. You can still choose a receipt photo from your library.")
                case .saveFailed(let message):
                    Text(message)
                }
            }
            .onChange(of: store.startOfToday) {
                if !hasSelectedDate { date = store.now }
            }
            .onChange(of: total) { reviewedAmount = false; duplicateConfirmed = false }
            .onChange(of: currencyCode) { old, new in
                guard old != new, let reading else { return }
                reviewedAmount = false
                duplicateConfirmed = false
                total = reading.currencyCode == new ? reading.total.map { Money(minorUnits: $0, currencyCode: new).decimalValue } : nil
            }
            .onChange(of: cardID) { duplicateConfirmed = false }
            .onChange(of: date) { duplicateConfirmed = false }
            .onChange(of: merchant) { duplicateConfirmed = false }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                beginScan { try await item.loadTransferable(type: Data.self) }
            }
            .haptic(.success, trigger: savedTicks)
            .haptic(.impact(weight: .light), trigger: reading) { _, new in new != nil }
            }
        }
        .onChange(of: purchases.isPro) { _, pro in
            if !pro {
                cancelScan()
                scanState = .idle
                isCameraPresented = false
                photoItem = nil
                total = nil
                merchant = ""
            }
        }
        .presentationDetents([.medium, .large])
        .onDisappear {
            cancelScan()
            saveTask?.cancel()
            saveTask = nil
        }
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

    private var currencyNeedsReview: Bool {
        guard let reading else { return false }
        return reading.currencyIsAmbiguous || (reading.currencyCode.map { $0 != currencyCode } ?? false)
    }

    private var possibleDuplicate: Bool {
        guard let amount = checkedTotal, let card = selectedCard else { return false }
        let note = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.payments.contains {
            $0.kind == .moneyOut && $0.cardID == card.id && $0.amount == amount
                && store.calendar.isDate($0.date, inSameDayAs: date)
                && $0.note.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare(note) == .orderedSame
        }
    }

    private var canSaveReceipt: Bool {
        guard let reading, checkedTotal != nil, selectedCard != nil, !store.isWriteBlocked,
              !isReading else { return false }
        return (reading.isTotalConfident && !currencyNeedsReview || reviewedAmount)
            && (!reading.dateIsAmbiguous || reviewedDate)
            && (!possibleDuplicate || duplicateConfirmed)
    }

    private func requestCamera() {
        guard purchases.isPro, !isReading, !isSaving, UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: isCameraPresented = true
        case .notDetermined:
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) {
                    guard purchases.isPro else { return }
                    isCameraPresented = UIImagePickerController.isSourceTypeAvailable(.camera)
                } else { alert = .cameraDenied }
            }
        case .restricted:
            alert = .cameraRestricted
        default: alert = .cameraDenied
        }
    }

    private func cancelScan() {
        scanGeneration = UUID()
        scanTask?.cancel()
        scanTask = nil
        if scanState.isReading { scanState = .idle }
    }

    private func openManualEntry() {
        cancelScan()
        saveTask?.cancel()
        saveTask = nil
        if let router, router.sheet == .snap {
            router.requestManualEntryFromReceipt()
        } else {
            dismiss()
        }
    }

    private func beginScan(_ load: @escaping @MainActor () async throws -> Data?) {
        guard purchases.isPro, !isSaving else { return }
        cancelScan()
        let token = scanGeneration
        scannedImageData = nil
        merchant = ""
        total = nil
        reviewedAmount = false
        reviewedDate = false
        duplicateConfirmed = false
        hasSelectedDate = false
        date = store.refreshTransactionClock()
        scanState = .reading(token)
        scanTask = Task {
            do {
                guard let data = try await load() else { throw CocoaError(.fileReadCorruptFile) }
                guard !Task.isCancelled, scanGeneration == token else { return }
                await read(data, token: token)
            } catch {
                guard !Task.isCancelled, scanGeneration == token else { return }
                scanState.finish(token: token, result: .failed)
            }
        }
    }

    private func read(_ data: Data, token: UUID) async {
        let code = currencyCode
        let digits = CurrencyInfo.fractionDigits(for: code)
        do {
            let (result, attachment) = try await ReceiptReader.read(imageData: data, fractionDigits: digits)
            guard await PurchaseManager.hasActiveProEntitlement() else { throw ProAccessError.subscriptionRequired }
            guard !Task.isCancelled, scanGeneration == token else { return }
            guard result.total != nil || result.merchant != nil else {
                scanState.finish(token: token, result: .failed)
                return
            }
            withAnimation(.appSmooth) {
                scannedImageData = attachment
                scanState.finish(token: token, result: .ready(result))
                merchant = result.merchant ?? ""
                total = result.currencyIsAmbiguous || result.currencyCode.map({ $0 != code }) == true || currencyCode != code
                    ? nil : result.total.map { Money(minorUnits: $0, currencyCode: code).decimalValue }
                if let receiptDate = result.date {
                    date = receiptDate
                    hasSelectedDate = true
                }
                category = MerchantRule.match(note: merchant, kind: .moneyOut, rules: store.merchantRules)
                    ?? ReceiptParser.suggestedCategory(merchant: merchant)
            }
        } catch is ProAccessError {
            guard !Task.isCancelled, scanGeneration == token else { return }
            await purchases.refreshEntitlements()
            guard !Task.isCancelled, scanGeneration == token else { return }
            scanState.finish(token: token, result: .idle)
        } catch {
            guard !Task.isCancelled, scanGeneration == token else { return }
            scanState.finish(token: token, result: .failed)
        }
    }

    private func save() {
        guard !isSaving, !isReading else { return }
        isSaving = true
        saveTask?.cancel()
        saveTask = Task { await saveIfEntitled() }
    }

    private func saveIfEntitled() async {
        defer { isSaving = false }
        guard await PurchaseManager.hasActiveProEntitlement() else {
            guard !Task.isCancelled else { return }
            await purchases.refreshEntitlements()
            scanState = .idle
            return
        }
        guard !Task.isCancelled else { return }
        let instant = store.refreshTransactionClock()
        if !hasSelectedDate, !store.calendar.isDate(date, inSameDayAs: instant) {
            date = instant
            duplicateConfirmed = false
        }
        guard canSaveReceipt, let amount = checkedTotal, let cardID = selectedCard?.id else { return }
        var payment = Payment(
            amount: amount,
            category: category,
            cardID: cardID,
            note: merchant.trimmingCharacters(in: .whitespaces),
            date: hasSelectedDate ? date : instant
        )
        if let imageData = scannedImageData {
            do {
                let filename = try await AttachmentStore.saveImageDataAsync(imageData)
                if Task.isCancelled {
                    AttachmentStore.delete(filename: filename)
                    return
                }
                payment.attachmentFilename = filename
            } catch {
                guard !Task.isCancelled else { return }
                alert = .saveFailed(AppLanguage.localized("Couldn't attach the receipt photo. Try saving again.", locale: locale))
                return
            }
        }
        guard !Task.isCancelled else {
            if let file = payment.attachmentFilename { AttachmentStore.delete(filename: file) }
            return
        }
        guard store.save(payment) else {
            if let file = payment.attachmentFilename { AttachmentStore.delete(filename: file) }
            alert = .saveFailed(store.saveProblem.map { AppLanguage.localized($0.message, locale: locale) } ?? AppLanguage.localized("Check the card and amount, then try again.", locale: locale))
            return
        }
        if let file = payment.attachmentFilename {
            AttachmentStore.releaseInFlight(file)
        }
        savedTicks += 1
        dismiss()
        onFinish()
    }
}
