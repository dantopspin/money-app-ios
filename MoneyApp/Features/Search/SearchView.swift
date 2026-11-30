import SwiftUI

/// The tab bar's search tab (the separate glass circle, `Tab(role: .search)`).
/// Finds any payment from anywhere: type, or tap a suggested category or card.
/// HIG: search that matters gets a primary position, and a search tab is it.
struct SearchView: View {
    @Environment(MoneyStore.self) private var store
    @State private var searchText = ""
    @State private var tokens: [HistoryToken] = []
    @State private var editingPayment: Payment?

    var body: some View {
        let isSearching = !searchText.trimmingCharacters(in: .whitespaces).isEmpty || !tokens.isEmpty
        let sections = isSearching ? store.daySections(matching: searchText, tokens: tokens, filter: .all) : []
        let suggestions = store.suggestedHistoryTokens(excluding: tokens)

        NavigationStack {
            List {
                if isSearching {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.payments) { payment in
                                HistoryRow(
                                    payment: payment,
                                    edit: { editingPayment = payment },
                                    copy: { store.duplicate(payment) },
                                    delete: { withAnimation(.appSmooth) { store.delete(payment) } }
                                )
                            }
                        } header: {
                            DayHeader(day: section.day, total: section.totalOut)
                        }
                    }
                } else if !suggestions.isEmpty {
                    // Hint at common data: often the search ends with one tap.
                    Section("Suggestions") {
                        ForEach(suggestions) { token in
                            Button {
                                withAnimation(.appSnappy) { tokens.append(token) }
                            } label: {
                                Label { Text(token.title) } icon: { Image.app(token.systemImage) }
                            }
                            .tint(Palette.ink)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if isSearching && sections.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else if !isSearching && suggestions.isEmpty {
                    ContentUnavailableView("Search your payments", systemImage: "magnifyingglass", description: Text("Notes, shops, cards, categories and amounts."))
                }
            }
            .searchable(
                text: $searchText,
                tokens: $tokens,
                suggestedTokens: .constant(suggestions),
                prompt: Text("Note, shop, card or amount")
            ) { token in
                Label { Text(token.title) } icon: { Image.app(token.systemImage) }
            }
            .navigationTitle("Search")
            .sheet(item: $editingPayment) { payment in
                AddPaymentSheet(editing: payment)
            }
        }
    }
}

#Preview {
    SearchView()
        .environment(MoneyStore.sample())
}
