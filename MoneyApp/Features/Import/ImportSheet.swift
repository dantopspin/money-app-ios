import SwiftUI
import UniformTypeIdentifiers

/// Pick a CSV from a bank or another app, preview it, choose a card, add.
/// Copies of payments you already have are skipped and counted.
struct ImportSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var isPickerPresented = true
    @State private var result: CSVImporter.Result?
    @State private var errorMessage: LocalizedStringResource?
    @State private var cardID: Card.ID?
    @State private var addedCount: Int?
    /// Kept so the file can be read again in another currency's decimals when the
    /// card changes: "1,234" is twelve pounds thirty-four and 1,234 yen.
    @State private var fileText: String?

    /// Rows belong to the card they are going on, not to the plan.
    private var importCurrencyCode: String {
        cardID.flatMap { store.card(id: $0)?.currencyCode } ?? store.currencyCode
    }

    var body: some View {
        NavigationStack {
            List {
                if let addedCount {
                    ContentUnavailableView {
                        Label("Added ^[\(addedCount) payment](inflect: true)", systemImage: "checkmark.circle.fill")
                    } description: {
                        Text("They're in History and already count toward today's number.")
                    } actions: {
                        Button("Done") { dismiss() }
                            .buttonStyle(.glassProminent)
                    }
                } else if let result {
                    Section {
                        Picker("Add to card", selection: $cardID) {
                            ForEach(store.cards) { card in
                                Text(card.name).tag(Optional(card.id))
                            }
                        }
                        LabeledContent("New payments", value: "\(newRows(in: result).count)")
                        if otherCurrencyCount(in: result) > 0 {
                            LabeledContent("Different currency", value: "\(otherCurrencyCount(in: result))")
                        }
                        if copyCount(in: result) > 0 {
                            LabeledContent("Copies skipped", value: "\(copyCount(in: result))")
                        }
                        if otherCurrencyCount(in: result) > 0 {
                            LabeledContent("In another currency", value: "\(otherCurrencyCount(in: result))")
                        }
                        if result.skippedLines > 0 {
                            LabeledContent("Lines we couldn't read", value: "\(result.skippedLines)")
                        }
                    }

                    Section("Preview") {
                        ForEach(newRows(in: result).prefix(30)) { row in
                            ImportRowView(row: row, currencyCode: importCurrencyCode)
                        }
                    }
                } else if let errorMessage {
                    ContentUnavailableView {
                        Label("Couldn't read that file", systemImage: "doc.questionmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Choose another file") { isPickerPresented = true }
                    }
                } else {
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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                if let result, addedCount == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add ^[\(newRows(in: result).count) payment](inflect: true)") { add(result) }
                            .buttonStyle(.glassProminent)
                            .disabled(newRows(in: result).isEmpty || cardID == nil)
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
            .haptic(.success, trigger: addedCount)
        }
    }

    private func newRows(in result: CSVImporter.Result) -> [ImportedRow] {
        result.rows.filter {
            store.importable($0, onto: importCurrencyCode)
                && !store.isLikelyCopy($0, currencyCode: importCurrencyCode, cardID: cardID)
        }
    }

    /// Rows the file marks as another currency than the chosen card's.
    private func otherCurrencyCount(in result: CSVImporter.Result) -> Int {
        result.rows.count { !store.importable($0, onto: importCurrencyCode) }
    }

    private func copyCount(in result: CSVImporter.Result) -> Int {
        result.rows.count - newRows(in: result).count - otherCurrencyCount(in: result)
    }

    private func read(_ picked: Result<URL, any Error>) {
        do {
            let url = try picked.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let text = try String(contentsOf: url, encoding: .utf8)
            fileText = text
            result = try CSVImporter.parse(text, fractionDigits: CurrencyInfo.fractionDigits(for: importCurrencyCode))
            errorMessage = nil
        } catch let error as CSVImporter.ImportError {
            result = nil
            errorMessage = switch error {
            case .empty: "The file has no payments in it."
            case .noDateColumn: "We couldn't find a date column. Check the first line has column names."
            case .noAmountColumn: "We couldn't find an amount column (or paid in and paid out)."
            case .unreadableDates: "The dates are in a format we don't know yet."
            }
        } catch {
            result = nil
            errorMessage = "The file couldn't be opened. Save it as UTF-8 CSV and try again."
        }
    }

    /// Reads the same file again for the card now chosen, so its amounts are
    /// scaled by that currency's minor units rather than the plan's.
    private func reparse() {
        guard let fileText, addedCount == nil else { return }
        result = try? CSVImporter.parse(fileText, fractionDigits: CurrencyInfo.fractionDigits(for: importCurrencyCode))
    }

    private func add(_ result: CSVImporter.Result) {
        guard let cardID else { return }
        withAnimation(.appSmooth) {
            addedCount = store.importPayments(newRows(in: result), into: cardID)
        }
    }
}

private struct ImportRowView: View {
    let row: ImportedRow
    let currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: Metrics.rowSpacing) {
            CategoryIcon(systemImage: row.category.systemImage)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.note.isEmpty ? String(localized: row.category.title) : row.note)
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
