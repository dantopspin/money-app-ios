import Foundation
import Testing
@testable import MoneyApp

/// Losing someone's money records is the one failure there is no recovering from.
/// A file that is there and cannot be read must never be mistaken for a first run.
@MainActor
struct PersistenceSafetyTests {
    let calendar = Calendar(identifier: .gregorian)

    func cleanDirectory() {
        for url in [MoneySnapshot.fileURL, MoneySnapshot.backupURL] {
            try? FileManager.default.removeItem(at: url)
        }
        let damaged = (try? FileManager.default.contentsOfDirectory(at: MoneySnapshot.directory, includingPropertiesForKeys: nil)) ?? []
        for url in damaged where url.lastPathComponent.hasPrefix("money-damaged-") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func sampleSnapshot() -> MoneySnapshot {
        let card = Card(name: "Everyday", currencyCode: "GBP", tint: .violet, openingBalance: 100_000)
        let start = calendar.startOfDay(for: .now)
        let end = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        return MoneySnapshot(
            cards: [card],
            payments: [Payment(amount: Money(minorUnits: 1_250, currencyCode: "GBP"), category: .eatingOut, cardID: card.id, note: "Lunch")],
            bills: [],
            plan: SpendingPlan(limit: Money(minorUnits: 100_000, currencyCode: "GBP"), start: start, end: end),
            checkItems: []
        )
    }

    @Test("Nothing saved is a first run")
    func noFileIsEmpty() throws {
        cleanDirectory()
        guard case .empty = MoneySnapshot.load() else {
            Issue.record("An empty documents folder should read as a first run")
            return
        }
    }

    @Test("A good file opens and is backed up")
    func goodFileLoads() throws {
        cleanDirectory()
        try sampleSnapshot().save()
        guard case .loaded(let snapshot) = MoneySnapshot.load() else {
            Issue.record("A file we just wrote should open")
            return
        }
        #expect(snapshot.payments.count == 1)
        #expect(FileManager.default.fileExists(atPath: MoneySnapshot.backupURL.path()))
        cleanDirectory()
    }

    @Test("An unreadable file is never read as empty, and is kept")
    func damagedFileIsKept() throws {
        cleanDirectory()
        try Data("{ not json at all".utf8).write(to: MoneySnapshot.fileURL)

        guard case .damaged(_, let keptAs) = MoneySnapshot.load() else {
            Issue.record("A file that cannot be decoded must report damage, not emptiness")
            return
        }
        let name = try #require(keptAs)
        #expect(FileManager.default.fileExists(atPath: MoneySnapshot.directory.appending(path: name).path()))
        // And the unreadable original is out of the way, so the next save can't
        // quietly write over it.
        #expect(FileManager.default.fileExists(atPath: MoneySnapshot.fileURL.path()) == false)
        cleanDirectory()
    }

    @Test("Yesterday's backup is used when today's file is damaged")
    func backupRecovers() throws {
        cleanDirectory()
        try sampleSnapshot().save()
        _ = MoneySnapshot.load() // writes the backup
        try Data("{".utf8).write(to: MoneySnapshot.fileURL)

        guard case .loaded(let snapshot) = MoneySnapshot.load() else {
            Issue.record("A good backup should be used when the main file is damaged")
            return
        }
        #expect(snapshot.payments.count == 1)
        cleanDirectory()
    }

    @Test("Truncating the file at any point never reads as a first run")
    func truncationIsNeverEmptiness() throws {
        cleanDirectory()
        try sampleSnapshot().save()
        let good = try Data(contentsOf: MoneySnapshot.fileURL)
        try? FileManager.default.removeItem(at: MoneySnapshot.backupURL)

        for cut in stride(from: 1, to: good.count, by: max(1, good.count / 25)) {
            try Data(good.prefix(cut)).write(to: MoneySnapshot.fileURL)
            if case .empty = MoneySnapshot.load() {
                Issue.record("A file truncated to \(cut) bytes read as a first run")
            }
            try? FileManager.default.removeItem(at: MoneySnapshot.backupURL)
        }
        cleanDirectory()
    }

    @Test("Deleting everything leaves nothing, not the sample month")
    func deleteAllIsEmpty() throws {
        cleanDirectory()
        let store = MoneyStore(snapshot: sampleSnapshot(), now: .now, calendar: calendar)
        try store.deleteAll()

        #expect(store.payments.isEmpty)
        #expect(store.cards.isEmpty)
        #expect(store.bills.isEmpty)
        #expect(store.plan.limit.minorUnits == 0)
        cleanDirectory()
    }

    @Test("Files saved before cycles existed still open")
    func oldFilesStillOpen() throws {
        let json = """
        {"cards":[{"id":"\(UUID().uuidString)","name":"Everyday","currencyCode":"GBP","tint":"violet","openingBalance":100000}],
         "payments":[],"bills":[],
         "plan":{"limit":{"minorUnits":100000,"currencyCode":"GBP"},"start":0,"end":2592000,"categoryLimits":{}},
         "checkItems":[]}
        """
        let snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: Data(json.utf8))
        #expect(snapshot.cards[0].isSpendable, "A card saved before spendable existed was lived on")
        #expect(snapshot.plan.rhythm == nil)
        #expect(snapshot.plan.cycleOpeningCash == nil)
        #expect(snapshot.archivedCycles.isEmpty)
    }
}
