import Foundation

/// Everything the store saves to disk.
struct MoneySnapshot: Codable, Sendable {
    var cards: [Card]
    var payments: [Payment]
    var bills: [Bill]
    var plan: SpendingPlan
    var checkItems: [CheckItem]

    private static var fileURL: URL {
        URL.documentsDirectory.appending(path: "money.json")
    }

    static func load() -> MoneySnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(MoneySnapshot.self, from: data)
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        try data.write(to: MoneySnapshot.fileURL, options: [.atomic, .completeFileProtection])
    }

    static func deleteSaved() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
