import SwiftUI
import UniformTypeIdentifiers

/// Explicit state machine for CSV import separating file reading, parsing,
/// preview, recoverable commit failure (preserving parsed rows for retry),
/// read/parse failure, and durable completion.
enum ImportPhase {
    case idle
    case reading
    case parsing
    case preview(CSVImporter.Result)
    case commitFailed(CSVImporter.Result, LocalizedStringResource)
    case failed(LocalizedStringResource)
    case imported(Int)

    var previewResult: CSVImporter.Result? {
        switch self {
        case .preview(let result), .commitFailed(let result, _): result
        default: nil
        }
    }

    var commitError: LocalizedStringResource? {
        if case .commitFailed(_, let message) = self { return message }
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

    var canCommit: Bool {
        switch self {
        case .preview, .commitFailed: true
        default: false
        }
    }

    static func afterCommit(count: Int, expected: Int, hasSaveError: Bool) -> ImportPhase {
        if count == 0, expected > 0 || hasSaveError {
            return .failed("Payments not saved")
        }
        return .imported(count)
    }

    static func afterCommit(
        result: CSVImporter.Result,
        count: Int,
        expected: Int,
        hasSaveError: Bool
    ) -> ImportPhase {
        if count == 0, expected > 0 || hasSaveError {
            return .commitFailed(result, "Payments could not be saved. Your existing data is unchanged.")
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
    private let preserveBalance: Bool
    @State private var initialURL: URL?
    @State private var isPickerPresented: Bool

    init(initialURL: URL? = nil, preserveBalance: Bool = false) {
        self.preserveBalance = preserveBalance
        _initialURL = State(initialValue: initialURL)
        _isPickerPresented = State(initialValue: initialURL == nil)
    }
    @State private var phase: ImportPhase = .idle
    @State private var cardID: Card.ID?
    /// Kept so the file can be read again in another currency's decimals when the
    /// card changes: "1,234" is twelve pounds thirty-four and 1,234 yen.
    @State private var fileText: String?
    @State private var preview = PreviewSummary()
    @State private var review: ImportReview?
    @State private var choices: [UUID: ImportReview.Choice] = [:]

    private var addCount: Int {
        guard let review else { return preview.newRows.count }
        return review.resolve(choices)?.additions.count ?? 0
    }
    @State private var importTask: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var statementRates: ExchangeRateService.StatementRates?

    private struct PreviewSummary {
        var newRows: [ImportedRow] = []
        var copies = 0
        var otherCurrencies = 0
    }

    /// Rows belong to the card they are going on, not to the plan.
    private var importCurrencyCode: String {
        selectedActiveCard?.currencyCode ?? store.currencyCode
    }

    private var selectedActiveCard: Card? {
        guard let cardID else { return nil }
        return store.activeCards.first { $0.id == cardID }
    }

    var body: some View {
        NavigationStack {
            List {
                switch phase {
                case .imported(let addedCount):
                    ContentUnavailableView {
                        Label("Added ^[\(addedCount) payment](inflect: true)", systemImage: "checkmark.circle.fill")
                    } description: {
                        if preserveBalance, let card = selectedActiveCard {
                            Text("Saved to History. The balance you entered for \(card.name) is unchanged.")
                        } else {
                            Text("Review the imported payments in History.")
                        }
                    } actions: {
                        Button("Done") { dismiss() }
                            .koppiGlassProminentButton()
                    }
                case .reading:
                    ProgressView("Reading file…")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 32)
                case .parsing:
                    ProgressView("Preparing preview…")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 32)
                case .preview(let result), .commitFailed(let result, _):
                    if let saveError = phase.commitError {
                        Section {
                            VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                                Label {
                                    Text("Couldn't save payments")
                                } icon: {
                                    Image.app("exclamationmark.triangle")
                                }
                                .font(.rowTitle)
                                .foregroundStyle(Palette.over)
                                Text(AppLanguage.localized(saveError, locale: locale))
                                    .font(.rowDetail)
                                    .foregroundStyle(Palette.iron)
                                Button("Retry import") { add() }
                                    .disabled(addCount == 0 || selectedActiveCard == nil || store.isWriteBlocked)
                                    .frame(minHeight: Metrics.minTapTarget)
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    Section {
                        if preserveBalance {
                            Text("Importing history will keep your current card balance.")
                                .font(.rowDetail)
                        }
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

                    if let review {
                        ImportCorrectionSection(review: review, choices: $choices)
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
                        Text(AppLanguage.localized(errorMessage, locale: locale))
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
                            .koppiGlassProminentButton()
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
                if phase.canCommit {
                    ToolbarItem(placement: .confirmationAction) {
                        ConfirmToolbarButton("Add ^[\(addCount) payment](inflect: true)") { add() }
                            .disabled(addCount == 0 || selectedActiveCard == nil || store.isWriteBlocked)
                    }
                }
            }
            .fileImporter(isPresented: $isPickerPresented, allowedContentTypes: [.commaSeparatedText, .plainText, .tabSeparatedText]) { picked in
                read(picked)
            }
            .task {
                if selectedActiveCard == nil { cardID = store.defaultCard?.id }
                if let url = initialURL {
                    initialURL = nil
                    read(.success(url))
                }
            }
            .onChange(of: cardID) { _, _ in reparse() }
            .onDisappear { importTask?.cancel(); generation = UUID() }
            .onChange(of: store.payments) { _, _ in updatePreview() }
            .onChange(of: store.cards) { _, _ in
                if selectedActiveCard == nil { cardID = store.defaultCard?.id }
                updatePreview()
            }
            .haptic(.success, trigger: phase.importedCount) { _, new in (new ?? 0) > 0 }
        }
    }

    private func updatePreview() {
        var summary = PreviewSummary()
        if let result = phase.previewResult {
            let eligible = result.rows.filter { $0.minorUnits > 0 && store.importable($0, onto: importCurrencyCode) }
            summary.otherCurrencies = result.rows.count { $0.minorUnits > 0 && !store.importable($0, onto: importCurrencyCode) }
            summary.newRows = store.newImportRows(eligible, currencyCode: importCurrencyCode, cardID: selectedActiveCard?.id)
            summary.copies = max(0, eligible.count - summary.newRows.count)
        }
        var next: ImportReview?
        if !preserveBalance, let card = selectedActiveCard, !summary.newRows.isEmpty,
           card.balanceAdjustments?.isEmpty == false {
            let candidate = ImportReview(card: card, balance: store.balance(of: card),
                planCurrency: store.currencyCode, rows: summary.newRows, calendar: store.calendar, cutoff: store.effectiveDateCutoff)
            if !candidate.overlaps.isEmpty { next = candidate }
        }
        if next != review { choices = [:] }
        review = next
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
        phase = .reading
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
        let source = importCurrencyCode
        let target = store.currencyCode
        let calendar = store.calendar
        phase = .parsing
        updatePreview()
        importTask = Task {
            let (parsed, cache) = await Task.detached(priority: .userInitiated) {
                let result = Result { try CSVImporter.parse(fileText, fractionDigits: digits, customCategories: categories) }
                var rates: ExchangeRateService.StatementRates?
                if source != target, case .success(let data) = result {
                    rates = ExchangeRateService.StatementRates(rows: data.rows, source: source, target: target, calendar: calendar)
                }
                return (result, rates)
            }.value
            guard !Task.isCancelled, generation == token else { return }
            statementRates = cache
            switch parsed {
            case .success(let value):
                phase = .preview(value)
            case .failure(let error):
                let message: LocalizedStringResource = switch error as? CSVImporter.ImportError {
                case .empty: "The file has no payments in it."
                case .noDateColumn: "We couldn't find a date column. Check the first line has column names."
                case .ambiguousAmounts: "Keep one amount column or a single pair of debit and credit columns, then try again."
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
        guard let result = phase.previewResult, !store.isWriteBlocked else { return }
        // Revalidate active account eligibility and duplicate detection before every commit/retry.
        guard let card = selectedActiveCard else {
            phase = .commitFailed(result, "The selected card is no longer available. Choose another active card and try again.")
            updatePreview()
            return
        }
        let previous = review
        updatePreview()
        guard previous == review else { return }
        let expected = addCount
        guard expected > 0 else {
            phase = .commitFailed(result, "All payments in this file are already in History.")
            return
        }
        withAnimation(.appSmooth) {
            let count = store.importPayments(result.rows, into: card.id, statementRates: statementRates, preserveBalance: preserveBalance,
                                             review: review, choices: choices)
            phase = ImportPhase.afterCommit(
                result: result,
                count: count,
                expected: expected,
                hasSaveError: store.saveError != nil
            )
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

private struct ImportCorrectionSection: View {
    let review: ImportReview
    @Binding var choices: [UUID: ImportReview.Choice]
    @Environment(\.locale) private var locale
    @Environment(MoneyStore.self) private var store

    var body: some View {
        Section {
            Text("Choose whether each payment was already included in the balance you confirmed.")
            ForEach(review.overlaps) { row in
                VStack(alignment: .leading, spacing: Metrics.rowTextSpacing) {
                    ImportRowView(row: row, currencyCode: review.balance.currencyCode)
                    if let index = review.indices[row.id] {
                        let correction = review.corrections[index]
                        Text(correction.date, format: .dateTime.day().month().year().locale(locale))
                            .font(.rowDetail)
                        LabeledContent("Adjustment", value: correction.delta.formatted(locale: locale))
                        if let actual = correction.actualBalance {
                            LabeledContent("Confirmed balance", value: actual.formatted(locale: locale))
                        }
                    }
                    Picker("How to import", selection: Binding(
                        get: { choices[row.id] }, set: { choices[row.id] = $0 }
                    )) {
                        Text("Choose").tag(nil as ImportReview.Choice?)
                        if review.canCover(row) && !store.sharing.isActive {
                            Text("Already included").tag(Optional(ImportReview.Choice.covered))
                        }
                        Text("Apply separately").tag(Optional(ImportReview.Choice.separate))
                        Text("Skip this payment").tag(Optional(ImportReview.Choice.skip))
                    }
                    .pickerStyle(.menu)
                }
            }
            if let resolved = review.resolve(choices) {
                LabeledContent("After import", value: resolved.result.formatted(locale: locale))
            } else if choices.count == review.overlaps.count {
                Text("Selected payments exceed the correction. Review your choices.")
                    .foregroundStyle(Palette.careText)
            }
        } header: {
            Text("Check earlier corrections")
        } footer: {
            Text("Already included replaces part or all of the correction. Apply separately changes the balance again. If unsure, skip the payment.")
        }
    }
}
