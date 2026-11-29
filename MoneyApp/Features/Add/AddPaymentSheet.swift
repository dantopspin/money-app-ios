import SwiftUI
import TipKit

/// Add in seconds: the keypad is already open, the main button is always in reach.
struct AddPaymentSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: AddPaymentModel
    @State private var isSnapPresented = false
    @State private var isVoicePresented = false

    init(editing payment: Payment? = nil) {
        _model = State(initialValue: AddPaymentModel(editing: payment, currencyCode: payment?.amount.currencyCode ?? "GBP"))
    }

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            VStack(spacing: 16) {
                Picker("Type", selection: $model.kind) {
                    ForEach(Payment.Kind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                if !model.isEditing {
                    CaptureModeRow(active: captureMode, onSelect: selectCapture)
                }

                Spacer(minLength: 0)

                AmountDisplay(input: model.input, currencyCode: currencyCode, kind: model.kind)

                if model.kind == .moneyOut {
                    CategoryChips(selection: $model.category)
                }

                PaymentDetailsRow(model: model)

                Keypad(allowsDecimal: model.input.fractionDigits > 0, onKey: model.press)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .navigationTitle(model.isEditing ? "Edit payment" : "Add payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
            }
            .safeAreaBar(edge: .bottom) {
                PrimaryActionButton(model.isEditing ? "Save changes" : "Save payment", action: save)
                    .disabled(!model.canSave)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
            .sheet(isPresented: $isSnapPresented) {
                SnapReceiptSheet { dismiss() }
            }
            .sheet(isPresented: $isVoicePresented) {
                VoiceEntrySheet { dismiss() }
            }
        }
        .horizontalBarsOnly()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .haptic(.impact(weight: .light, intensity: 0.6), trigger: model.keyTicks)
        .haptic(.error, trigger: model.refusedTicks)
        .task {
            if model.cardID == nil {
                model.cardID = store.cards.first?.id
            }
        }
        .onChange(of: model.cardID) {
            model.matchCurrency(currencyCode)
        }
        .onChange(of: model.note) {
            model.suggestCategory(from: store.payments)
        }
    }

    /// Amounts are typed in the picked card's currency; the store converts them
    /// to the plan currency at today's rate when saving.
    private var currencyCode: String {
        model.cardID.flatMap { store.card(id: $0)?.currencyCode } ?? store.currencyCode
    }

    /// The highlight follows whichever sheet is up and returns to Type when it closes.
    private var captureMode: CaptureMode {
        if isVoicePresented { .say } else if isSnapPresented { .snap } else { .type }
    }

    private func selectCapture(_ mode: CaptureMode) {
        switch mode {
        case .type: break
        case .say: isVoicePresented = true
        case .snap: isSnapPresented = true
        }
    }

    private func save() {
        guard let payment = model.makePayment(currencyCode: currencyCode) else { return }
        store.save(payment)
        Task { await VoiceTip.paymentSaved.donate() }
        dismiss()
    }
}

#Preview {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            AddPaymentSheet()
        }
        .environment(MoneyStore.sample())
}
