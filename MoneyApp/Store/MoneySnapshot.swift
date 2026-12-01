import Foundation

/// Everything the store saves to disk.
struct MoneySnapshot: Codable, Sendable {
    var cards: [Card]
    var payments: [Payment]
    var bills: [Bill]
    var plan: SpendingPlan
    var checkItems: [CheckItem]
    var debts: [Debt]
    var things: [OwnedThing]

    init(
        cards: [Card],
        payments: [Payment],
        bills: [Bill],
        plan: SpendingPlan,
        checkItems: [CheckItem],
        debts: [Debt] = [],
        things: [OwnedThing] = []
    ) {
        self.cards = cards
        self.payments = payments
        self.bills = bills
        self.plan = plan
        self.checkItems = checkItems
        self.debts = debts
        self.things = things
    }

    private enum CodingKeys: String, CodingKey {
        case cards, payments, bills, plan, checkItems, debts, things
    }

    /// Files saved before debts and owned things existed still open.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cards = try container.decode([Card].self, forKey: .cards)
        payments = try container.decode([Payment].self, forKey: .payments)
        bills = try container.decode([Bill].self, forKey: .bills)
        plan = try container.decode(SpendingPlan.self, forKey: .plan)
        checkItems = try container.decodeIfPresent([CheckItem].self, forKey: .checkItems) ?? []
        debts = try container.decodeIfPresent([Debt].self, forKey: .debts) ?? []
        things = try container.decodeIfPresent([OwnedThing].self, forKey: .things) ?? []
    }

    private static var fileURL: URL {
        URL.documentsDirectory.appending(path: "money.json")
    }

    static func load() -> MoneySnapshot? {
        try? read(from: fileURL)
    }

    /// Only a genuinely missing file is a first launch. Read and decoding failures
    /// must never be treated as permission to overwrite existing financial data.
    static func read(from url: URL = fileURL) throws -> MoneySnapshot? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        return try JSONDecoder().decode(MoneySnapshot.self, from: data)
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        try data.write(to: MoneySnapshot.fileURL, options: [.atomic, .completeFileProtection])
    }

    /// Throws if the file is there and couldn't be removed; nothing saved counts as deleted.
    static func deleteSaved() throws {
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }
}
