import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct MerchantRuleTests {
    @Test func exactNormalizedMatchAndManualChoice() {
        let rule = MerchantRule(merchant: "  Café  Central ", kind: .moneyOut, category: .groceries)
        #expect(MerchantRule.match(note: "cafe central", kind: .moneyOut, rules: [rule]) == .groceries)
        #expect(MerchantRule.match(note: "cafe", kind: .moneyOut, rules: [rule]) == nil)
        #expect(MerchantRule.match(note: "cafe central", kind: .moneyIn, rules: [rule]) == nil)
        let model = AddPaymentModel(editing: nil, currencyCode: "GBP")
        model.note = "Cafe Central"
        model.selectCategory(.other)
        model.suggestCategory(from: [], rules: [rule])
        #expect(model.category == .other)
    }

    @Test func oldSnapshotDefaultsRulesToEmpty() throws {
        let data = try JSONEncoder().encode(MoneySnapshot.empty(currencyCode: "GBP", now: .now, calendar: .current))
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["version"] = 13
        json.removeValue(forKey: "merchantRules")
        let decoded = try JSONDecoder().decode(MoneySnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.merchantRules.isEmpty)
    }
}
