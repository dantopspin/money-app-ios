import SwiftUI

/// "Main currency · British Pound (GBP)". Your region's currency first, then
/// the common ones, then every ISO currency.
struct CurrencyPickerRow: View {
    @Binding var currencyCode: String
    @Environment(\.locale) private var locale

    var body: some View {
        Picker(selection: $currencyCode) {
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
        } label: {
            Label("Main currency", systemImage: "banknote")
        }
        .pickerStyle(.navigationLink)
        .font(.rowTitle)
        .padding()
        .background(Palette.bone, in: .rect(cornerRadius: Metrics.tileRadius))
    }

    private var common: [String] {
        let regional = locale.currency?.identifier
        let list = ["GBP", "USD", "EUR", "KZT", "UZS", "RUB", "INR", "JPY", "TRY", "AED"]
        return ([regional].compactMap(\.self) + list).reduce(into: [String]()) { result, code in
            if !result.contains(code) { result.append(code) }
        }
    }

    private var all: [String] {
        Locale.commonISOCurrencyCodes.filter { !common.contains($0) }
    }

    private func name(for code: String) -> String {
        let name = locale.localizedString(forCurrencyCode: code) ?? code
        return "\(name) (\(code))"
    }
}
