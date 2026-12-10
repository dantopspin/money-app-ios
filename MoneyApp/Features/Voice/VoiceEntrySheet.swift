import SwiftUI

/// Say it: "Coffee 4.50, taxi 12, Netflix 10.99 every month" becomes three
/// cards to check, then "Save all 3". Typing the same sentence works too,
/// so it's useful without a mic, in the simulator and in a quiet office.
struct VoiceEntrySheet: View {
    let onFinish: @MainActor () -> Void
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var capture = SpeechCapture()
    @State private var typed = ""
    @State private var hasManualOverride = false
    @State private var items: [SpokenPayment] = []
    @State private var cardID: Card.ID?
    @State private var savedTicks = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var saveFailed = false
    @FocusState private var isTypedFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                    MicButton(capture: capture)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)

                    TranscriptView(capture: capture)

                    if store.activeCards.count > 1 {
                        Picker("Pay with", selection: $cardID) {
                            ForEach(store.activeCards) { card in
                                Text("\(card.name) · \(card.currencyCode)").tag(Optional(card.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Palette.ink)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
                        .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
                    }

                    if items.isEmpty {
                        VoiceExamples()
                    } else {
                        VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                            SectionHeader(title: "Check these")
                            ForEach($items) { $item in
                                SpokenPaymentRow(item: $item, currencyCode: activeCurrencyCode) {
                                    withAnimation(.appSmooth) { items.removeAll { $0.id == item.id } }
                                }
                            }
                        }
                        .transition(.appRise)
                    }

                    TextField("Or type it: coffee 4.50, taxi 12", text: Binding(get: { typed }, set: { value in
                        hasManualOverride = true
                        typed = value
                    }), axis: .vertical)
                        .font(.rowDetail)
                        .lineLimit(1...3)
                        .focused($isTypedFocused)
                        .submitLabel(.done)
                        .padding(14)
                        .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
                        .onSubmit(parseTyped)
                }
                .padding(.horizontal)
                .padding(.bottom, Metrics.sectionSpacing)
            }
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton { isTypedFocused = false }
            .softTopEdge()
            .navigationTitle("Say it")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel, action: close)
                }
            }
            .koppiSafeAreaBar(edge: .bottom) {
                if !items.isEmpty {
                    PrimaryActionButton(saveTitle, isEnabled: selectedCard != nil && !store.isWriteBlocked, action: saveAll)
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                }
            }
            .animation(.appSmooth, value: items.isEmpty)
            .task {
                if cardID == nil { cardID = store.defaultCard?.id }
            }
            .onChange(of: capture.isListening) { _, listening in
                if listening {
                    // Starting a new mic session allows live speech to populate the draft again.
                    hasManualOverride = false
                }
            }
            .onChange(of: capture.transcriptRevision) { _, _ in
                // Final callbacks can publish text and transition to idle together.
                // SpeechCapture already rejects callbacks from superseded sessions.
                guard !hasManualOverride, !capture.transcript.isEmpty else { return }
                typed = capture.transcript
            }
            .onChange(of: typed) { _, text in
                parse(text)
            }
            .onChange(of: cardID) { _, _ in
                parse(typed)
            }
            .haptic(.success, trigger: savedTicks)
            .haptic(.impact(weight: .light), trigger: items.count)
        }
        .alert("Payments not saved", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check the amounts. A repeating bill in another currency also needs today's exchange rate.")
        }
        .horizontalBarsOnly()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { capture.interrupt() }
        }
        .onDisappear { capture.cancel() }
    }

    private var selectedCard: Card? {
        if let cardID { return store.card(id: cardID) }
        return store.defaultCard
    }

    private var activeCurrencyCode: String {
        selectedCard?.currencyCode ?? store.defaultCard?.currencyCode ?? store.currencyCode
    }

    private var saveTitle: LocalizedStringResource {
        items.count == 1 ? "Save payment" : "Save all \(items.count)"
    }

    private func parseTyped() {
        parse(typed)
    }

    private func parse(_ text: String) {
        let parsed = SpokenPaymentParser.parse(text, fractionDigits: CurrencyInfo.fractionDigits(for: activeCurrencyCode))
        items = SpokenPayment.preservingCategories(from: items, in: parsed)
    }

    private func saveAll() {
        guard let cardID = selectedCard?.id, !store.isWriteBlocked else { return }
        capture.cancel()
        guard store.saveSpoken(items, cardID: cardID) else { saveFailed = true; return }
        savedTicks += 1
        dismiss()
        onFinish()
    }

    private func close() {
        capture.cancel()
        dismiss()
    }
}

#Preview {
    VoiceEntrySheet { }
        .environment(MoneyStore.sample())
}
