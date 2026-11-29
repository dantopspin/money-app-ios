import SwiftUI

/// Add in seconds: the keypad is already open, the main button is always in reach.
struct AddPaymentSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: AddPaymentModel
    @State private var isCaptureAlertPresented = false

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
                    CaptureModeRow(onUnavailable: showCaptureAlert)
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
            .alert("Coming in the next build", isPresented: $isCaptureAlertPresented) {
                Button("Type it instead", role: .cancel) { }
            } message: {
                Text("Say it and Snap it need speech and receipt reading, which aren't wired up yet.")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: model.keyTicks)
        .sensoryFeedback(.error, trigger: model.refusedTicks)
        .task {
            if model.cardID == nil {
                model.cardID = store.cards.first?.id
            }
        }
        .onChange(of: model.note) {
            model.suggestCategory(from: store.payments)
        }
    }

    private var currencyCode: String {
        store.currencyCode
    }

    private func showCaptureAlert() {
        isCaptureAlertPresented = true
    }

    private func save() {
        guard let payment = model.makePayment(currencyCode: currencyCode) else { return }
        store.save(payment)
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
