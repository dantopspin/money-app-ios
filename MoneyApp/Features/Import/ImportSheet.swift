import SwiftUI
import UniformTypeIdentifiers

/// Explicit state machine for CSV import so loading, preview, failure, and completion
/// are mutually exclusive and errors can never be shadowed by a stale preview.
enum ImportPhase {
    case idle
    case loading
    case preview(CSVImporter.Result)
    case failed(LocalizedStringResource)
    case imported(Int)

    var previewResult: CSVImporter.Result? {
        if case .preview(let result) = self { return result }
        return nil
    }

    var importedCount: Int? {
        if case .imported(let count) = self { return count }
        return nil
    }

    var isImported: Bool {
        if case .imported = self { return true }
        return false
    }

    static func afterCommit(count: Int, expected: Int, hasSaveError: Bool) -> ImportPhase {
        if count == 0, expected > 0 || hasSaveError {
            return .failed("Payments not saved")
        }
        return .imported(count)
    }
}

/// Pick a CSV from a bank or another app, preview it, choose a card, add.
/// Copies of payments you already have are skipped and counted.
struct ImportSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var isPickerPresented = true
    @State private var phase: ImportPhase = .idle
    @State private var cardID: Card.ID?
    /// Kept so the file can be read again in another currency's decimals when the
    /// card changes: "1,234" is twelve pounds thirty-four and 1,234 yen.
    @State private var fileText: String?
    @State private var preview = PreviewSummary()
    @State private var importTask: Task<Void, Never>?
    @State private var generation = UUID()

    private struct PreviewSummary {
        var newRows: [ImportedRow] = []
        var copies = 0
        var otherCurrencies = 0
    }

    /// Rows belong to the card they are going on, not to the plan.
    private var importCurrencyCode: String {
        cardID.flatMap { store.card(id: $0)?.currencyCode } ?? store.currencyCode
    }

    var body: some View {
        NavigationStack {
            List {
                switch phase {
                case .imported(let addedCount):
                    ContentUnavailableView {
                        Label("Added ^[\(addedCount) payment](inflect: true)", systemImage: "checkmark.circle.fill")
                    } description: {
                        Text("They're in History and already count toward today's number.")
                    } actions: {
                        Button("Done") { dismiss() }
                            .buttonStyle(.glassProminent)
                    }
                case .loading:
                    ProgressView("Reading file…")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 32)
                case .preview(let result):
                    Section {
                        Picker("Add to card", selection: $cardID) {
                            ForEach(store.activeCards) { card in
                                Text(card.name).tag(Optional(card.id))
                            }
                        }
                        LabeledContent("New payments", value: "\(preview.newRows.count)")
                        if preview.otherCurrencies > 0 {
                            LabeledContent("Different currency", value: "\(preview.otherCurrencies)")
                        }
                        if preview.copies > 0 {
                            LabeledContent("Copies skipped", value: "\(preview.copies)")
                        }
                        if result.skippedLines > 0 {
                            LabeledContent("Lines we couldn't read", value: "\(result.skippedLines)")
                        }
                    }

                    if !preview.newRows.isEmpty {
                        Section {
                            ForEach(preview.newRows.prefix(30)) { row in
                                ImportRowView(row: row, currencyCode: importCurrencyCode)
                            }
                        } header: {
                            Text("Preview")
                        } footer: {
                            if preview.newRows.count > 30 {
                                Text("Showing 30 of \(preview.newRows.count)")
                            }
                        }
                    }
                case .failed(let errorMessage):
                    ContentUnavailableView {
                        Label("Couldn't read that file", systemImage: "doc.questionmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Choose another file") { isPickerPresented = true }
                    }
                case .idle:
                    ContentUnavailableView {
                        Label { Text("Import payments") } icon: { Image.app("square.and.arrow.down") }
                    } description: {
                        Text("A CSV from your bank or another money app. It needs a date and an amount column.")
                    } actions: {
                        Button("Choose a file") { isPickerPresented = true }
                            .buttonStyle(.glassProminent)
                    }
                }
            }
            .navigationTitle("Import")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if !phase.isImported {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                }
                if case .preview = phase {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add ^[\(preview.newRows.count) payment](inflect: true)", role: .confirm) { add() }
                            .disabled(preview.newRows.isEmpty || cardID == nil || store.isWriteBlocked)
                    }
                }
            }
            .fileImporter(isPresented: $isPickerPresented, allowedContentTypes: [.commaSeparatedText, .plainText, .tabSeparatedText]) { picked in
                read(picked)
            }
            .task {
                if cardID == nil { cardID = store.defaultCard?.id }
            }
            .onChange(of: cardID) { _, _ in reparse() }
            .onDisappear { importTask?.cancel(); generation = UUID() }
            .onChange(of: store.payments) { _, _ in updatePreview() }
            .haptic(.success, trigger: phase.importedCount)
        }
    }

    private func updatePreview() {
        var summary = PreviewSummary()
        if let result = phase.previewResult {
            let eligible = result.rows.filter { $0.minorUnits > 0 && store.importable($0, onto: importCurrencyCode) }
            summary.otherCurrencies = result.rows.count { $0.minorUnits > 0 && !store.importable($0, onto: importCurrencyCode) }
            summary.newRows = store.newImportRows(eligible, currencyCode: importCurrencyCode, cardID: cardID)
            summary.copies = max(0, eligible.count - summary.newRows.count)
        }
        preview = summary
    }

    private func read(_ picked: Result<URL, any Error>) {
        importTask?.cancel()
        generation = UUID()
        let token = generation
        fileText = nil
        let url: URL
        switch picked {
        case .success(let pickedURL):
            url = pickedURL
        case .failure(let error):
            if (error as? CocoaError)?.code != .userCancelled {
                phase = .failed("The file couldn't be opened. Save it as UTF-8 CSV and try again.")
            } else {
                phase = .idle
            }
            updatePreview()
            return
        }
        phase = .loading
        updatePreview()
        importTask = Task {
            let text = await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return nil as String? }
                return CSVImporter.decode(data)
            }.value
            guard !Task.isCancelled, generation == token else { return }
            guard let text else {
                phase = .failed("The file couldn't be opened. Save it as UTF-8 CSV and try again.")
                updatePreview()
                return
            }
            fileText = text
            reparse()
        }
    }

    private func reparse() {
        guard let fileText, !phase.isImported else { return }
        importTask?.cancel()
        generation = UUID()
        let token = generation
        let digits = CurrencyInfo.fractionDigits(for: importCurrencyCode)
        let categories = store.customCategories
        phase = .loading
        updatePreview()
        importTask = Task {
            let parsed = await Task.detached(priority: .userInitiated) {
                Result { try CSVImporter.parse(fileText, fractionDigits: digits, customCategories: categories) }
            }.value
            guard !Task.isCancelled, generation == token else { return }
            switch parsed {
            case .success(let value):
                phase = .preview(value)
            case .failure(let error):
                let message: LocalizedStringResource = switch error as? CSVImporter.ImportError {
                case .empty: "The file has no payments in it."
                case .noDateColumn: "We couldn't find a date column. Check the first line has column names."
                case .noAmountColumn: "We couldn't find an amount column (or paid in and paid out)."
                case .unreadableDates: "The dates are in a format we don't know yet."
                case nil: "The file couldn't be opened. Save it as UTF-8 CSV and try again."
                }
                phase = .failed(message)
            }
            updatePreview()
        }
    }

    private func add() {
        guard let cardID, !store.isWriteBlocked else { return }
        updatePreview()
        let expected = preview.newRows.count
        let rows = phase.previewResult?.rows ?? []
        withAnimation(.appSmooth) {
            let count = store.importPayments(rows, into: cardID)
            phase = ImportPhase.afterCommit(count: count, expected: expected, hasSaveError: store.saveError != nil)
            updatePreview()
        }
    }
}

private struct ImportRowView: View {
    @Environment(MoneyStore.self) private var store
    let row: ImportedRow
    let currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: Metrics.rowSpacing) {
            CategoryIcon(systemImage: store.categorySymbol(row.category))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.note.isEmpty ? store.categoryName(row.category) : row.note)
                    .font(.rowTitle)
                    .lineLimit(1)
                Text(row.date, format: .dateTime.day().month().year())
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
            }
            Spacer(minLength: 8)
            Text((row.isMoneyIn ? "+" : "−") + Money(minorUnits: row.minorUnits, currencyCode: currencyCode).formatted(locale: locale))
                .font(.rowValue)
                .foregroundStyle(row.isMoneyIn ? Palette.ok : Palette.ink)
                .lineLimit(1)
        }
    }
}
