import Foundation
import Testing
@testable import MoneyApp

/// Losing someone's money records is the one failure there is no recovering from.
/// A file that is there and cannot be read must never be mistaken for a first run.
@MainActor
struct PersistenceSafetyTests {
    @Test("Failed durable import leaves no partially added payments")
    func importRollback() throws {
        let snapshot = sampleSnapshot()
        let writer = SnapshotWriter(save: { _ in throw CocoaError(.fileWriteNoPermission) })
        let store = MoneyStore(snapshot: snapshot, writer: writer)
        let card = try #require(store.defaultCard)
        let row = ImportedRow(date: store.now, minorUnits: 123, isMoneyIn: false, note: "Import rollback fixture", category: .other)
        #expect(store.importPayments([row, row], into: card.id) == 0)
        #expect(store.payments.map(\.id) == snapshot.payments.map(\.id))
        #expect(store.saveError != nil)
    }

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
         "plan":{"limit":{"minorUnits":100000,"currencyCode":"GBP"},"start":0,"end":2592000,"categoryLimits":[]},
         "checkItems":[]}
        """
        let snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: Data(json.utf8))
        #expect(snapshot.cards[0].isSpendable, "A card saved before spendable existed was lived on")
        #expect(snapshot.plan.rhythm == nil)
        #expect(snapshot.plan.cycleOpeningCash == nil)
        #expect(snapshot.archivedCycles.isEmpty)
    }
}

/// A file written by a newer build decodes what an older build knows, drops what
/// it doesn't, and writes the shorter version back. That turns "update the app"
/// into "your history is gone", so the older build has to recognise it and stop.
@MainActor
struct SchemaVersionTests {
    let calendar = Calendar(identifier: .gregorian)

    func cleanDirectory() {
        for url in [MoneySnapshot.fileURL, MoneySnapshot.backupURL] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    @Test("A file from a newer build is refused, not read and rewritten")
    func newerFileIsRefused() throws {
        cleanDirectory()
        let json = """
        {"version":\(MoneySnapshot.currentVersion + 1),
         "cards":[],"payments":[],"bills":[],
         "plan":{"limit":{"minorUnits":100000,"currencyCode":"GBP"},"start":0,"end":2592000,"categoryLimits":[]},
         "checkItems":[]}
        """
        try Data(json.utf8).write(to: MoneySnapshot.fileURL)

        guard case .tooNew(let version) = MoneySnapshot.load() else {
            Issue.record("A newer file must be recognised rather than decoded")
            return
        }
        #expect(version == MoneySnapshot.currentVersion + 1)
        // And it is still exactly where it was.
        #expect(FileManager.default.fileExists(atPath: MoneySnapshot.fileURL.path()))
        cleanDirectory()
    }

    @Test("A store that refused a newer file writes nothing")
    func blockedStoreDoesNotWrite() throws {
        cleanDirectory()
        let json = """
        {"version":\(MoneySnapshot.currentVersion + 1),
         "cards":[],"payments":[],"bills":[],
         "plan":{"limit":{"minorUnits":100000,"currencyCode":"GBP"},"start":0,"end":2592000,"categoryLimits":[]},
         "checkItems":[]}
        """
        let original = Data(json.utf8)
        try original.write(to: MoneySnapshot.fileURL)

        let store = MoneyStore.launch(now: .now, calendar: calendar)
        #expect(store.isWriteBlocked)
        #expect(store.loadFailure?.needsNewerApp == true)

        store.save()
        let onDisk = try Data(contentsOf: MoneySnapshot.fileURL)
        #expect(onDisk == original, "The newer file was overwritten by a build that couldn't read it")
        cleanDirectory()
    }

    @Test("Our own files carry the current version and round-trip")
    func ownFilesAreVersioned() throws {
        cleanDirectory()
        let start = calendar.startOfDay(for: .now)
        let snapshot = MoneySnapshot(
            cards: [],
            payments: [],
            bills: [],
            plan: SpendingPlan(
                limit: Money(minorUnits: 0, currencyCode: "GBP"),
                start: start,
                end: calendar.date(byAdding: .day, value: 30, to: start) ?? start
            ),
            checkItems: []
        )
        #expect(snapshot.version == MoneySnapshot.currentVersion)
        try snapshot.save()
        guard case .loaded(let reloaded) = MoneySnapshot.load() else {
            Issue.record("Our own file should open")
            return
        }
        #expect(reloaded.version == MoneySnapshot.currentVersion)
        cleanDirectory()
    }
}

@MainActor
struct SnapshotOrderingTests {
    @Test func olderWritesCannotResurrectDeletedData() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "snapshot.json")
        let writer = SnapshotWriter(save: { snapshot in
            try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
        }, remove: {
            try FileManager.default.removeItem(at: file)
        })
        let snapshot = MoneyStore.sampleSnapshot(now: .now, calendar: .current)
        try writer.write(snapshot, sequence: 2)
        let original = try Data(contentsOf: file)
        var stale = snapshot
        stale.payments = []
        try writer.write(stale, sequence: 1)
        #expect(try Data(contentsOf: file) == original)
        try writer.delete(sequence: 3)
        for sequence in 1...3 { try writer.write(stale, sequence: sequence) }
        #expect(!FileManager.default.fileExists(atPath: file.path()))
        try writer.write(snapshot, sequence: 4)
        #expect(FileManager.default.fileExists(atPath: file.path()))
    }
}

@MainActor
struct RecoveryFileTests {
    @Test func damagedRecoveryCopyIsNotFirstRun() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("damaged".utf8).write(to: folder.appending(path: "money.json"))
        if case .damaged = MoneySnapshot.load(from: folder) {} else { Issue.record("Expected damaged data") }
        if case .damaged = MoneySnapshot.load(from: folder) {} else { Issue.record("Recovery copy must prevent first-run") }
    }

    @Test func newerBackupIsNotFirstRun() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("{\"version\":999}".utf8).write(to: folder.appending(path: "money-backup.json"))
        if case .tooNew(let version) = MoneySnapshot.load(from: folder) {
            #expect(version == 999)
        } else { Issue.record("Newer backup must be preserved") }
    }
}

@MainActor
struct RefactorRecoveryRegressionTests {
    @Test("A newer backup survives loading an older primary snapshot")
    func newerBackupSurvives() throws {
        let helper = PersistenceSafetyTests()
        helper.cleanDirectory()
        defer { helper.cleanDirectory() }
        var backup = helper.sampleSnapshot()
        backup.version = MoneySnapshot.currentVersion + 1
        let bytes = try JSONEncoder().encode(backup)
        try helper.sampleSnapshot().save()
        try bytes.write(to: MoneySnapshot.backupURL)
        guard case .tooNew(let version) = MoneySnapshot.load() else {
            Issue.record("Newer backup must block older writes")
            return
        }
        #expect(version == backup.version)
        #expect(try Data(contentsOf: MoneySnapshot.backupURL) == bytes)
    }
}
