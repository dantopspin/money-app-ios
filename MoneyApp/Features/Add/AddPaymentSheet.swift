import PhotosUI
import SwiftUI

/// Add in seconds. "The card is the form": in order of importance, expense or
/// income, the amount (typed straight onto the card you pay with), the card,
/// the time, a note, then what it was for. The keypad is already open and the
/// save button sits right above it.
struct AddPaymentSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("today.maskBalances") private var maskBalances = false
    @State private var model: AddPaymentModel
    /// Say, Snap or New card while its sheet is up. One value, so only one can be open.
    @State private var sheet: AddSheet?
    private enum AddAlert: Identifiable {
        case duplicate(Payment)
        case paymentFailed(PaymentProblem)
        case attachmentFailed(String)

        var id: String {
            switch self {
            case .duplicate(let payment): "duplicate.\(payment.id)"
            case .paymentFailed(let p): "payment.\(p)"
            case .attachmentFailed(let m): "attachment.\(m)"
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .duplicate: "Already recorded?"
            case .paymentFailed: "Payment not saved"
            case .attachmentFailed: "Attachment error"
            }
        }
    }

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var attachmentTask: Task<Void, Never>?
    @State private var didSave = false
    @State private var alert: AddAlert?
    @State private var selectedBillID: Bill.ID?
    @FocusState private var isReceivedAmountFocused: Bool
    @FocusState private var isNoteFocused: Bool
    /// The payment being edited, so its old amount isn't counted twice.
    private let original: Payment?
    private let onNewPaymentSaved: (UUID) -> Void

    init(editing payment: Payment? = nil, onNewPaymentSaved: @escaping (UUID) -> Void = { _ in }) {
        original = payment
        self.onNewPaymentSaved = onNewPaymentSaved
        _model = State(initialValue: AddPaymentModel(editing: payment, currencyCode: payment?.amount.currencyCode ?? "GBP"))
    }

    /// A new payment filled in from `template` (Today's Log again → Edit amount).
    init(template: Payment, onNewPaymentSaved: @escaping (UUID) -> Void = { _ in }) {
        original = nil
        self.onNewPaymentSaved = onNewPaymentSaved
        _model = State(initialValue: AddPaymentModel(template: template))
    }

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if dynamicTypeSize.isAccessibilitySize {
                        if original?.kind == .move {
                            Text("Move money").font(.rowTitle)
                        } else {
                            KindSwitch(kind: $model.kind, allowsMove: original == nil && selectableCards.count > 1)
                                .disabled(original?.billID != nil)
                                .containerHorizontalMargins()
                        }
                    }

                    if selectableCards.isEmpty {
                        NewCardTile { sheet = .newCard }
                            .containerHorizontalMargins()
                    } else {
                        PayWithCarousel(cards: selectableCards, selection: $model.cardID) { card, isSelected in
                            PaymentCardFace(
                                card: card,
                                balance: model.balanceBefore(card, in: store),
                                input: model.input,
                                kind: model.kind,
                                isSelected: isSelected
                            )
                        }
                    }

                    meter
                        .frame(minHeight: 20)

                    VStack(spacing: 10) {
                        detailsRow
                            .containerHorizontalMargins()

                        if isNoteFocused && !maskBalances && selectedBillID == nil {
                            merchantCompletion
                                .containerHorizontalMargins()
                        }

                        if original == nil, let payoff = store.creditCardPayoffPreset {
                            Button {
                                model.kind = .move
                                model.cardID = payoff.source.id
                                model.matchCurrency(payoff.source.currencyCode)
                                model.destinationCardID = payoff.destination.id
                            } label: {
                                Label("Pay off credit card", systemImage: "creditcard")
                                    .font(.rowTitle)
                                    .foregroundStyle(Palette.violetText)
                                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
                            }
                            .buttonStyle(.pressableAction)
                            .containerHorizontalMargins()
                        }
                        switch model.kind {
                        case .moneyOut:
                            CategoryChips(selection: $model.category, options: store.categories(isIncome: false), suggested: model.suggestedCategory, onSelect: model.selectCategory)
                        case .moneyIn:
                            CategoryChips(selection: $model.incomeCategory, options: store.categories(isIncome: true), suggested: model.suggestedCategory, onSelect: model.selectCategory)
                        case .move:
                            destinationPicker
                                .containerHorizontalMargins()
                        }
                        if !matchingBills.isEmpty {
                            billMatchPicker.containerHorizontalMargins()
                        }

                    }
                    if dynamicTypeSize.isAccessibilitySize && !isTextEntryFocused {
                        paymentControls
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.top, for: .alignment)

            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !dynamicTypeSize.isAccessibilitySize && !isTextEntryFocused {
                    paymentControls
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                        .background(Palette.ground)
                }
            }
            // As on the board: grey ground, with white keys, chips and pills on it.
            .containerBackground(Palette.ground, for: .navigation)
            .toolbarTitleDisplayMode(.inline)
            .keyboardDoneButton { isReceivedAmountFocused = false; isNoteFocused = false }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                if !dynamicTypeSize.isAccessibilitySize {
                    ToolbarItem(placement: .principal) {
                        if original?.kind == .move {
                            Text("Move money").font(.rowTitle)
                        } else {
                            KindSwitch(kind: $model.kind, allowsMove: original == nil && store.activeCards.count > 1)
                                .disabled(original?.billID != nil)
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    moreMenu
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .say: VoiceEntrySheet { dismiss() }
                case .snap: SnapReceiptSheet { dismiss() }
                case .date:
                    NavigationStack {
                        DatePicker("When", selection: Binding(get: { model.date }, set: { model.selectDate($0) }), displayedComponents: [.date])
                            .datePickerStyle(.graphical)
                            .padding(.horizontal)
                            .navigationTitle("When")
                            .toolbarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    ConfirmToolbarButton("Done") { self.sheet = nil }
                                }
                            }
                    }
                    .presentationDetents([.medium, .large])
                case .newCard:
                    CardEditorSheet(defaultCurrency: store.currencyCode) { card in
                        model.cardID = card.id
                    }
                case .attachmentPreview:
                    if let filename = model.attachmentFilename {
                        AttachmentPreviewSheet(filename: filename) {
                            if filename != original?.attachmentFilename {
                                AttachmentStore.delete(filename: filename)
                            }
                            model.attachmentFilename = nil
                            self.sheet = nil
                        }
                    }
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                attachmentTask?.cancel()
                let originalFilename = original?.attachmentFilename
                attachmentTask = Task {
                    defer { selectedPhotoItem = nil }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else { return }
                        guard !Task.isCancelled else { return }
                        let filename = try await AttachmentStore.saveImageDataAsync(data)
                        if Task.isCancelled {
                            AttachmentStore.delete(filename: filename)
                            return
                        }
                        if let old = model.attachmentFilename, old != originalFilename {
                            AttachmentStore.delete(filename: old)
                        }
                        model.attachmentFilename = filename
                    } catch {
                        if !Task.isCancelled {
                            alert = .attachmentFailed(error.localizedDescription)
                        }
                    }
                }
            }
            .onDisappear {
                attachmentTask?.cancel()
                attachmentTask = nil
                if let staged = model.attachmentFilename, staged != original?.attachmentFilename {
                    if didSave {
                        AttachmentStore.releaseInFlight(staged)
                    } else {
                        AttachmentStore.delete(filename: staged)
                    }
                }
            }
        }
        .alert(
            alert?.title ?? "",
            isPresented: Binding { alert != nil } set: { if !$0 { alert = nil } },
            presenting: alert
        ) { current in
            if case .duplicate(let payment) = current {
                Button("Save anyway") { commit(payment) }
                Button("Cancel", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: { current in
            switch current {
            case .duplicate: Text("A similar payment on this account has the same date and amount. Save a second payment?")
            case .paymentFailed(let problem): Text(problem.message)
            case .attachmentFailed(let message): Text(message)
            }
        }
        .horizontalBarsOnly()
        .presentationDetents([.large])
        .presentationBackground(Palette.ground)
        .presentationDragIndicator(.visible)
        .haptic(.error, trigger: model.refusedTicks)
        .task { model.start(in: store) }
        .task(id: transferPair) {
            guard model.kind == .move, let destination, destination.currencyCode != currencyCode else { return }
            updateTransferQuote()
            _ = await store.refreshRates()
            guard !Task.isCancelled else { return }
            updateTransferQuote()
        }
        .onChange(of: model.input) { selectedBillID = nil; updateTransferQuote() }
        .onChange(of: model.date) { selectedBillID = nil }
        .onChange(of: store.startOfToday) { model.updateToday(store.now) }
        .onChange(of: store.rates) { updateTransferQuote() }
        .onChange(of: model.cardID) {
            selectedBillID = nil
            isReceivedAmountFocused = false
            model.matchCurrency(currencyCode)
            updateTransferQuote()
        }
        .onChange(of: model.destinationCardID) {
            isReceivedAmountFocused = false
            updateTransferQuote()
        }
        .onChange(of: store.paymentsRevision) {
            if isNoteFocused { suggestCategory() }
        }
        .onChange(of: model.note) {
            suggestCategory()
        }
        .onChange(of: model.kind) {
            selectedBillID = nil
            if model.kind != .move { isReceivedAmountFocused = false }
            suggestCategory()
        }
        .onKeyPress { press in
            guard !isTextEntryFocused else { return .ignored }
            return handleHardwareKey(press)
        }
    }

    private func suggestCategory() {
        guard !model.isEditing, model.kind != .move else { return }
        let categories = Set(store.categories(isIncome: model.kind == .moneyIn))
        let rules = store.merchantRules.filter { $0.kind == model.kind && categories.contains($0.category) }
        model.suggestCategory(from: store.payments, rules: rules, revision: store.paymentsRevision)
    }

    @ViewBuilder private var merchantCompletion: some View {
        if let choice = model.merchantChoice(in: store) {
            Button {
                model.note = choice.name
                if let account = choice.account { model.cardID = account.id }
                isNoteFocused = false
            } label: {
                HStack {
                    Image.app("clock.arrow.circlepath")
                    if let account = choice.account {
                        Text("Use \(choice.name) · \(account.name)")
                    } else {
                        Text("Use \(choice.name)")
                    }
                }
                .font(.rowDetail)
                .foregroundStyle(Palette.violetText)
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
            }
            .buttonStyle(.pressableAction)
        }
    }

    // MARK: Pieces

    private var isTextEntryFocused: Bool {
        isNoteFocused || isReceivedAmountFocused
    }

    /// Keep the save action away from the system keyboard's Done control.
    /// At accessibility sizes the controls scroll with the form instead of
    /// consuming the space needed for payment details.
    private var paymentControls: some View {
        VStack(spacing: 6) {
            PrimaryActionButton(saveTitle, isEnabled: model.canSave && selectedCard != nil && (model.kind != .move || transferReady), action: save)
                .containerHorizontalMargins()
            Keypad(
                allowsDecimal: model.input.fractionDigits > 0 || model.input.pendingOperator == .multiply || model.input.pendingOperator == .divide,
                showsOperators: true,
                compact: true,
                showsEquals: true,
                equalsEnabled: model.input.isCalculating && !model.input.hasInvalidExpression,
                keyFill: Palette.paper,
                onKey: model.press
            )
                .containerHorizontalMargins()
        }
    }

    /// Time, then note: the two details after the card.
    private var detailsRow: some View {
        @Bindable var model = model

        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Menu {
                Button("Today") { model.selectToday(store.refreshTransactionClock()) }
                Button("Yesterday") {
                    let instant = store.refreshTransactionClock()
                    model.selectDate(store.calendar.date(byAdding: .day, value: -1, to: instant) ?? instant)
                }
                Button("Another day…") { sheet = .date }
            } label: {
                PillLabel(verbatim: dayLabel, systemImage: "clock", weight: .semibold, vertical: 12.25)
                    .background(Palette.paper, in: .capsule)
            }
            .tint(Palette.ink)
            .accessibilityLabel(Text("When: \(dayLabel)"))

            HStack(spacing: 8) {
                Image.app("pencil")
                    .foregroundStyle(Palette.iron)
                    .accessibilityHidden(true)
                TextField("Add a note", text: $model.note)
                    .limitLength($model.note, to: TextLimit.note)
                    .focused($isNoteFocused)
                    .font(.rowDetail)
                    .submitLabel(.done)
            }
            .padding(.horizontal, PillLabel.textInset(height: Metrics.minTapTarget))
            .frame(minHeight: Metrics.minTapTarget)
            .background(Palette.paper, in: .capsule)

            if model.attachmentFilename != nil {
                Button {
                    sheet = .attachmentPreview
                } label: {
                    Image.app("paperclip")
                        .foregroundStyle(Palette.violetText)
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .background(Palette.lavender, in: .circle)
                }
                .buttonStyle(.pressableAction)
                .accessibilityLabel(Text("View receipt attachment"))
            } else {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Image.app("paperclip")
                        .foregroundStyle(Palette.iron)
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .background(Palette.paper, in: .circle)
                }
                .accessibilityLabel(Text("Attach receipt photo"))
            }
        }
    }

    /// Say it, Snap it and New card. Out of the way: typing is the main path.
    private var moreMenu: some View {
        Menu {
            if !model.isEditing {
                Button { sheet = .say } label: {
                    Label { Text(CaptureMode.say.title) } icon: { Image.app(CaptureMode.say.systemImage) }
                }
                Button { sheet = .snap } label: {
                    Label { Text(ProFeature.receipt.allows(isPro: purchases.isPro) ? "Snap it" : "Snap it · Pro") } icon: {
                        Image.app(ProFeature.receipt.allows(isPro: purchases.isPro) ? CaptureMode.snap.systemImage : "lock")
                    }
                }
                Divider()
            }
            if original == nil, store.cards.count > 1 {
                Button { model.kind = .move } label: {
                    Label { Text("Move between cards") } icon: { Image.app("arrow.left.arrow.right") }
                }
            }
            Button { sheet = .newCard } label: {
                Label {
                    Text(ProFeature.additionalCards.allows(isPro: purchases.isPro, cardCount: store.cards.count) ? "New card" : "New card · Pro")
                } icon: {
                    Image.app(ProFeature.additionalCards.allows(isPro: purchases.isPro, cardCount: store.cards.count) ? "plus" : "lock")
                }
            }
        } label: {
            Label { Text("More ways to add") } icon: { Image.app("ellipsis") }
        }
    }

    /// What today's number does after this payment. Hidden while editing and for
    /// bill payments, which don't come out of today.
    @ViewBuilder
    private var meter: some View {
        if let line = meterLine {
            Text(line.text)
                .font(.medeo(15, weight: line.isWarning ? .semibold : .regular, relativeTo: .subheadline))
                .foregroundStyle(line.color)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
                .contentTransition(.opacity)
                .animation(.appSmooth, value: line.isWarning)
        }
    }

    private var meterLine: MeterLine? {
        func prefix(_ converted: Money?) -> String {
            converted.map { "≈ \($0.formatted(locale: locale)) · " } ?? ""
        }
        return switch model.meter(in: store) {
        case nil: nil
        case .moneyIn: MeterLine("Money coming in", Palette.iron, warning: false)
        case .goesTo(let name): MeterLine("Goes to \(name)", Palette.ok, warning: false)
        case .left(let left): MeterLine("\(planMoney(left)) left to spend today", Palette.iron, warning: false)
        case .over(let over): MeterLine("\(planMoney(over)) over today’s budget", Palette.careText, warning: true)
        case .countsOn(let date): MeterLine("Counts on \(date.formatted(.dateTime.day().month().locale(locale)))", Palette.iron, warning: false)
        case .leftAfter(let left, let converted): MeterLine("\(prefix(converted))\(planMoney(left)) left today after this", Palette.iron, warning: false)
        case .overAfter(let over, let converted): MeterLine("\(prefix(converted))\(planMoney(over)) over today’s budget", Palette.careText, warning: true)
        }
    }

    private var saveTitle: LocalizedStringResource {
        if model.input.hasInvalidExpression { return "Finish calculation" }
        if model.kind == .move {
            if destination == nil { return "Choose destination" }
            if !transferReady { return "Enter amount received" }
            if model.isEditing { return "Save changes" }
            let amount = AmountDisplay.resultText(model.input, currencyCode: currencyCode, locale: locale)
            return "Move \(amount)"
        }
        if model.isEditing { return "Save changes" }
        guard !model.input.isEmpty else { return "Enter an amount" }
        let amount = AmountDisplay.resultText(model.input, currencyCode: currencyCode, locale: locale)
        return model.kind == .moneyIn ? "Save income \(amount)" : "Save \(amount)"
    }

    private func handleHardwareKey(_ press: KeyPress) -> KeyPress.Result {
        if press.key == .delete {
            model.press(.delete)
            return .handled
        }
        if press.key == .return {
            if model.input.isCalculating {
                model.press(.equals)
            } else if model.canSave && selectedCard != nil && (model.kind != .move || transferReady) {
                save()
            }
            return .handled
        }
        guard press.characters.count == 1, let char = press.characters.first else { return .ignored }
        switch char {
        case "0"..."9":
            if let digit = char.wholeNumberValue {
                model.press(.digit(digit))
                return .handled
            }
        case ".", ",":
            model.press(.decimal)
            return .handled
        case "+": model.press(.operation(.add)); return .handled
        case "-", "−": model.press(.operation(.subtract)); return .handled
        case "*", "×": model.press(.operation(.multiply)); return .handled
        case "/", "÷": model.press(.operation(.divide)); return .handled
        case "=": model.press(.equals); return .handled
        default: break
        }
        return .ignored
    }

    // MARK: Numbers

    private var matchingBills: [Bill] {
        guard original == nil, model.kind == .moneyOut,
              let payment = model.makePayment(currencyCode: currencyCode) else { return [] }
        return store.matchingBills(for: payment)
    }

    private var billMatchPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(matchingBills) { bill in
                Button {
                    selectedBillID = selectedBillID == bill.id ? nil : bill.id
                } label: {
                    Label {
                        Text("Is this your \(bill.name) bill?")
                            .font(.rowDetail)
                    } icon: {
                        Image(systemName: selectedBillID == bill.id ? "checkmark.circle.fill" : "circle")
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
                }
                .buttonStyle(.pressableAction)
                .accessibilityAddTraits(selectedBillID == bill.id ? .isSelected : [])
            }
            Text("Select the bill to mark it paid when you save.")
                .font(.caption)
                .foregroundStyle(Palette.iron)
        }
        .padding(12)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.tileRadius))
    }

    private var selectableCards: [Card] {
        var result = store.activeCards
        if let originalID = original?.cardID,
           !result.contains(where: { $0.id == originalID }),
           let archived = store.card(id: originalID) {
            result.append(archived)
        }
        return result
    }

    private var eligibleDestinations: [Card] {
        guard let source = selectedCard else { return [] }
        return store.activeCards.filter {
            $0.id != source.id
        }
    }

    private var destinationPicker: some View {
        @Bindable var model = model
        return VStack(alignment: .leading) {
            Picker("To account", selection: $model.destinationCardID) {
                Text("Choose destination").tag(Optional<Card.ID>.none)
                ForEach(eligibleDestinations) { card in
                    Text("\(card.name) · \(card.currencyCode)").tag(Optional(card.id))
                }
            }
            .pickerStyle(.menu)
            .tint(Palette.ink)
            .padding(.horizontal, PillLabel.textInset(height: Metrics.minTapTarget))
            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
            .background(Palette.paper, in: .capsule)
            if let destination, destination.currencyCode != currencyCode {
                TextField("Amount received (\(destination.currencyCode))", value: Binding(get: { model.receivedMajor }, set: { model.setReceivedManually($0) }), format: .number)
                    .keyboardType(CurrencyInfo.fractionDigits(for: destination.currencyCode) == 0 ? .numberPad : .decimalPad)
                    .focused($isReceivedAmountFocused)
                    .font(.rowTitle)
                    .padding(.horizontal, PillLabel.textInset(height: Metrics.minTapTarget))
                    .frame(minHeight: Metrics.minTapTarget)
                    .background(Palette.paper, in: .capsule)
                if let rate = model.transferRate, let date = model.transferRateDate {
                    Text("1 \(currencyCode) = \(rate.formatted(.number.precision(.fractionLength(0...6)))) \(destination.currencyCode) · \(date.formatted(.dateTime.day().month()))")
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                }
                Text("Enter the actual credited amount. Record any separate bank fee as an expense.")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            } else if eligibleDestinations.isEmpty {
                Text("Add another account to move money.")
                    .font(.rowDetail)
            }
        }
    }

    private var destination: Card? {
        eligibleDestinations.first { $0.id == model.destinationCardID }
    }

    private var transferPair: String {
        "\(model.kind.rawValue):\(model.cardID?.uuidString ?? ""):\(model.destinationCardID?.uuidString ?? "")"
    }

    private func updateTransferQuote() {
        guard let destination, model.kind == .move else { return }
        model.updateTransferQuote(from: currencyCode, to: destination.currencyCode, rates: store.rates)
    }

    private var transferReady: Bool {
        guard let destination else { return false }
        return model.makePayment(currencyCode: currencyCode, destinationCurrency: destination.currencyCode) != nil
    }

    private var selectedCard: Card? {
        model.cardID.flatMap { store.card(id: $0) }
    }

    private var currencyCode: String { model.currencyCode(in: store) }

    /// "Today", "Yesterday" or "Sat 28 Nov".
    private var dayLabel: String {
        let calendar = store.calendar
        if calendar.isDate(model.date, inSameDayAs: store.now) { return AppLanguage.localized("Today", locale: locale) }
        if calendar.isDate(model.date, inSameDayAs: yesterday) { return AppLanguage.localized("Yesterday", locale: locale) }
        return model.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
    }

    /// This time yesterday.
    private var yesterday: Date {
        store.calendar.date(byAdding: .day, value: -1, to: store.now) ?? store.now
    }

    private func planMoney(_ minorUnits: Int) -> String {
        Money(minorUnits: minorUnits, currencyCode: store.currencyCode).formatted(locale: locale)
    }

    private func save() {
        model.updateToday(store.refreshTransactionClock())
        guard let payment = model.makePayment(currencyCode: currencyCode, destinationCurrency: destination?.currencyCode) else { return }
        if original == nil, selectedBillID == nil, payment.hasLikelyDuplicate(in: store.payments, calendar: store.calendar) {
            alert = .duplicate(payment)
            return
        }
        commit(payment)
    }

    private func commit(_ payment: Payment) {
        guard !didSave else { return }
        // One transaction for every consequence, so they move together while the sheet
        // shrinks back into the +: the row rises into Today's payments, the number and
        // the card's balance roll, the bar shortens, Undo comes up. Saved first, then
        // dismissed: the money is right even if the animation is interrupted.
        let saved = withAnimation(.appSmooth) {
            if let selectedBillID, matchingBills.contains(where: { $0.id == selectedBillID }) {
                return store.saveMatchingBill(payment, billID: selectedBillID)
            }
            return store.save(payment)
        }
        if saved {
            didSave = true
            if original == nil, payment.kind != .move { onNewPaymentSaved(payment.id) }
            dismiss()
        } else if let saveProblem = store.saveProblem { alert = .paymentFailed(saveProblem) }
    }
}

/// A line under the cards about today's number.
private struct MeterLine {
    let text: LocalizedStringResource
    let color: Color
    let isWarning: Bool

    init(_ text: LocalizedStringResource, _ color: Color, warning: Bool) {
        self.text = text
        self.color = color
        self.isWarning = warning
    }
}

/// The one sheet Add can show on top of itself.
/// `date` is the calendar for days before yesterday.
private enum AddSheet: String, Identifiable {
    case say, snap, newCard, date, attachmentPreview

    var id: Self { self }
}

#Preview {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            AddPaymentSheet()
        }
        .environment(MoneyStore.sample())
        .environment(PurchaseManager())
}

/// Expense, Income or a two-sided Move between accounts.
private struct KindSwitch: View {
    @Binding var kind: Payment.Kind
    var allowsMove = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 0))
        layout {
            option(.moneyOut, title: "Expense", selectedText: Palette.ink)
            option(.moneyIn, title: "Income", selectedText: Palette.ok)
            if allowsMove {
                option(.move, title: "Move", selectedText: Palette.violetText)
            }
        }
        .padding(3)
        .background(Palette.ink.opacity(0.07), in: .capsule)
        .animation(.appSnappy, value: kind)
        .haptic(.selection, trigger: kind)
    }

    private func option(_ value: Payment.Kind, title: LocalizedStringResource, selectedText: Color) -> some View {
        let isSelected = kind == value
        return Button {
            kind = value
        } label: {
            Text(title)
                .font(.medeo(17, weight: .semibold, relativeTo: .body))
                .foregroundStyle(isSelected ? selectedText : Palette.iron)
                .padding(.horizontal, 10)
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 38)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Palette.paper)
                            .shadow(color: Palette.ink.opacity(0.12), radius: 2, y: 1)
                    }
                }
                .frame(minHeight: Metrics.minTapTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }
}
