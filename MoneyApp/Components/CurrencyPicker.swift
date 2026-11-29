import SwiftUI

/// Form-style currency picker: the region's currency and common ones first, then all.
struct CurrencyPicker: View {
    @Binding var currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        Picker("Currency", selection: $currencyCode) {
            Section {
                ForEach(common, id: \.self) { code in
                    Text(name(for: code)).tag(code)
                }
            }
            Section("All currencies") {
                ForEach(all, id: \.self) { code in
                    Text(name(for: code)).tag(code)
                }
            }
        }
        .pickerStyle(.navigationLink)
    }

    private var common: [String] {
        let list = [locale.currency?.identifier, currencyCode, "GBP", "USD", "EUR", "KZT", "UZS", "RUB", "INR", "JPY", "TRY", "AED"]
        return list.compactMap(\.self).reduce(into: [String]()) { result, code in
            if !result.contains(code) { result.append(code) }
        }
    }

    private var all: [String] {
        Locale.commonISOCurrencyCodes.filter { !common.contains($0) }
    }

    private func name(for code: String) -> String {
        "\(locale.localizedString(forCurrencyCode: code) ?? code) (\(code))"
    }
}
