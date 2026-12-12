import SwiftUI

extension CustomCategory.Tint {
    var color: Color {
        switch self {
        case .violetText: Palette.violetText
        case .ink: Palette.ink
        case .iron: Palette.iron
        case .careText: Palette.careText
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .violetText: "Violet"
        case .ink: "Ink"
        case .iron: "Grey"
        case .careText: "Amber"
        }
    }
}

extension MoneyStore {
    func displayTitle(for payment: Payment, locale: Locale = AppLanguage.activeEffectiveLocale()) -> String {
        guard payment.note.isEmpty, payment.kind != .move else { return payment.displayTitle }
        return categoryName(payment.category, locale: locale)
    }

    func historyTokenTitle(_ token: HistoryToken, locale: Locale = AppLanguage.activeEffectiveLocale()) -> String {
        if case .category(let category) = token { return categoryName(category, locale: locale) }
        return token.title
    }

    func historyTokenSymbol(_ token: HistoryToken) -> String {
        if case .category(let category) = token { return categorySymbol(category) }
        return token.systemImage
    }
}

struct CategoriesSettingsView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @State private var editor: CategoryEditorTarget?

    var body: some View {
        List {
            categorySection("Spending", income: false)
            categorySection("Income", income: true)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.ground)
        .softTopEdge()
        .navigationTitle("Categories")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New category", systemImage: "plus") { editor = .new }
                    .disabled(store.isWriteBlocked)
            }
        }
        .sheet(item: $editor) { target in
            CategoryEditor(target: target)
        }
    }

    private func categorySection(_ title: LocalizedStringResource, income: Bool) -> some View {
        Section {
            ForEach(store.categories(isIncome: income)) { category in
                if let custom = store.categoryDetails(category) {
                    Button { editor = .edit(custom) } label: { row(category) }
                        .buttonStyle(.plain)
                        .disabled(store.isWriteBlocked)
                } else {
                    row(category)
                }
            }
        } header: {
            SettingsHeader(title)
        }
    }

    private func row(_ category: SpendCategory) -> some View {
        HStack(spacing: 12) {
            Image.app(store.categorySymbol(category))
                .foregroundStyle(store.categoryDetails(category)?.tint.color ?? Palette.violetText)
                .frame(width: 36, height: 36)
                .background(Palette.paper, in: .rect(cornerRadius: Metrics.tileRadius))
                .accessibilityHidden(true)
            Text(store.categoryName(category, locale: locale))
                .font(.medeo(17, relativeTo: .body))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Circle()
                .fill(store.categoryDetails(category)?.tint.color ?? Palette.violetText)
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            if store.categoryDetails(category) != nil {
                Image.app("chevron.right")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: Metrics.minTapTarget)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private enum CategoryEditorTarget: Identifiable {
    case new, edit(CustomCategory)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let category): category.id.uuidString
        }
    }

    var existing: CustomCategory? {
        if case .edit(let category) = self { return category }
        return nil
    }
}

private struct CategoryEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    let target: CategoryEditorTarget
    @State private var name: String
    @State private var symbol: String
    @State private var tint: CustomCategory.Tint
    @State private var income: Bool
    @State private var replacement: SpendCategory
    @State private var confirmingDelete = false
    @State private var error: LocalizedStringResource?

    init(target: CategoryEditorTarget) {
        self.target = target
        _name = State(initialValue: target.existing?.name ?? "")
        _symbol = State(initialValue: target.existing?.systemImage ?? "tag")
        _tint = State(initialValue: target.existing?.tint ?? .violetText)
        _income = State(initialValue: target.existing?.isIncome ?? false)
        _replacement = State(initialValue: target.existing?.isIncome == true ? .income : .other)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Category name", text: $name)
                        .limitLength($name, to: TextLimit.name)
                        .font(.medeo(17, relativeTo: .body))
                        .textInputAutocapitalization(.words)
                        .frame(minHeight: Metrics.minTapTarget)
                    if target.existing == nil {
                        Picker("Type", selection: $income) {
                            Text("Spending").tag(false)
                            Text("Income").tag(true)
                        }
                    }
                } footer: {
                    if let error { Text(error).foregroundStyle(Palette.over) }
                    else if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Text("Enter a category name.") }
                }
                Section("Icon") {
                    Picker("Symbol", selection: $symbol) {
                        ForEach(CustomCategory.symbols, id: \.self) { icon in
                            Label { Text(icon.replacingOccurrences(of: ".", with: " ")) } icon: { Image.app(icon) }
                                .tag(icon)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    .frame(minHeight: Metrics.minTapTarget)
                }
                Section("Color") {
                    Picker("Color", selection: $tint) {
                        ForEach(CustomCategory.Tint.allCases, id: \.self) { color in
                            Label { Text(color.title) } icon: {
                                Circle().fill(color.color).frame(width: 20, height: 20)
                            }
                            .tag(color)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    .frame(minHeight: Metrics.minTapTarget)
                }
                if let existing = target.existing {
                    Section {
                        Picker("Reassign to", selection: $replacement) {
                            ForEach(store.categories(isIncome: existing.isIncome).filter { $0 != existing.category }) { category in
                                Text(store.categoryName(category, locale: locale)).tag(category)
                            }
                        }
                        Button("Delete category", role: .destructive) { confirmingDelete = true }
                            .frame(minHeight: Metrics.minTapTarget)
                    } footer: {
                        Text("Payments, recurring bills, limits and pending items will be reassigned, not deleted.")
                    }
                }
            }
            .navigationTitle(target.existing == nil ? "New category" : "Edit category")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { ConfirmToolbarButton("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(store.isWriteBlocked)
                }
            }
            .confirmationDialog("Delete category?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Reassign and delete", role: .destructive, action: delete)
            } message: {
                Text("Existing records will be kept under the replacement category.")
            }
        }
    }

    private func save() {
        do {
            if let existing = target.existing {
                try store.updateCategory(id: existing.id, name: name, symbol: symbol, tint: tint)
            } else {
                try store.addCategory(name: name, symbol: symbol, tint: tint, isIncome: income)
            }
            dismiss()
        } catch { show(error) }
    }

    private func delete() {
        guard let existing = target.existing else { return }
        do {
            try store.deleteCategory(id: existing.id, replacement: replacement)
            dismiss()
        } catch { show(error) }
    }

    private func show(_ failure: any Error) {
        if let problem = failure as? MoneyStore.CategoryProblem {
            error = switch problem {
            case .invalidNameOrSymbol: "Enter a name and choose a valid icon."
            case .duplicateName: "A category with that name already exists."
            case .limitOverflow: "The combined limit is too large. Choose another category."
            case .invalidReplacement: "Choose a different replacement category."
            case .notFound: "This category no longer exists."
            case .writeBlocked: "Your data is currently read-only."
            }
        } else {
            error = "Couldn't save the category."
        }
    }
}
