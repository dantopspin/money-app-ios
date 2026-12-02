import Foundation

/// Everything the store saves to disk.
struct MoneySnapshot: Codable, Sendable {
    /// The shape of the saved file.
    ///
    /// Fields are added with `decodeIfPresent`, so an older file opens in a newer
    /// build. The other direction is the dangerous one: a newer file opened by an
    /// older build decodes what it knows, drops what it doesn't, and writes the
    /// shorter version back over it. This number lets a build recognise a file it
    /// is too old to understand and refuse to touch it.
    ///
    /// Bump it when a change can't survive that round trip.
    static let currentVersion = 6

    var version: Int
    var cards: [Card]
    var payments: [Payment]
    var bills: [Bill]
    var plan: SpendingPlan
    var checkItems: [CheckItem]
    var debts: [Debt]
    var things: [OwnedThing]
    /// Pay cycles that have closed, oldest first.
    var archivedCycles: [CycleSummary]
    /// The cycle that closed and has not been shown to anyone yet. Today shows it
    /// once and clears it, so it survives a force quit between rolling and reading.
    var unseenCycleSummary: CycleSummary?
    /// The card bills and caught payments come out of. `nil` falls back to the
    /// first spendable card, so there is never an arbitrary choice.
    var defaultCardID: Card.ID?

    init(
        version: Int = MoneySnapshot.currentVersion,
        cards: [Card],
        payments: [Payment],
        bills: [Bill],
        plan: SpendingPlan,
        checkItems: [CheckItem],
        debts: [Debt] = [],
        things: [OwnedThing] = [],
        archivedCycles: [CycleSummary] = [],
        unseenCycleSummary: CycleSummary? = nil,
        defaultCardID: Card.ID? = nil
    ) {
        self.version = version
        self.cards = cards
        self.payments = payments
        self.bills = bills
        self.plan = plan
        self.checkItems = checkItems
        self.debts = debts
        self.things = things
        self.archivedCycles = archivedCycles
        self.unseenCycleSummary = unseenCycleSummary
        self.defaultCardID = defaultCardID
    }

    /// Nothing at all: what "delete everything" leaves behind, and where a file
    /// that could not be read starts again from. Never the sample month — asking
    /// to erase your data and being shown invented payments is its own kind of loss.
    static func empty(currencyCode: String, now: Date, calendar: Calendar) -> MoneySnapshot {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: PayRhythm.monthly.defaultDaysToPayday, to: today) ?? today
        return MoneySnapshot(
            cards: [],
            payments: [],
            bills: [],
            plan: SpendingPlan(
                limit: .zero(currencyCode),
                start: today,
                end: end,
                rhythm: .monthly,
                cycleOpeningCash: 0
            ),
            checkItems: []
        )
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case cards, payments, bills, plan, checkItems, debts, things
        case archivedCycles, unseenCycleSummary, defaultCardID
    }

    /// A file from a build that is newer than this one.
    struct TooNew: Error {
        var version: Int
    }

    /// Files saved before debts, owned things and cycles existed still open.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Files written before versioning carry no number and are version 0.
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 0
        guard version <= MoneySnapshot.currentVersion else { throw TooNew(version: version) }
        cards = try container.decode([Card].self, forKey: .cards)
        payments = try container.decode([Payment].self, forKey: .payments)
        bills = try container.decode([Bill].self, forKey: .bills)
        plan = try container.decode(SpendingPlan.self, forKey: .plan)
        checkItems = try container.decodeIfPresent([CheckItem].self, forKey: .checkItems) ?? []
        debts = try container.decodeIfPresent([Debt].self, forKey: .debts) ?? []
        things = try container.decodeIfPresent([OwnedThing].self, forKey: .things) ?? []
        archivedCycles = try container.decodeIfPresent([CycleSummary].self, forKey: .archivedCycles) ?? []
        unseenCycleSummary = try container.decodeIfPresent(CycleSummary.self, forKey: .unseenCycleSummary)
        defaultCardID = try container.decodeIfPresent(Card.ID.self, forKey: .defaultCardID)
    }

    // MARK: Files

    static var directory: URL { URL.documentsDirectory }
    static var fileURL: URL { directory.appending(path: "money.json") }
    /// The last file that opened cleanly. Written after every successful load.
    static var backupURL: URL { directory.appending(path: "money-backup.json") }

    /// What `load` found. A file that is there but unreadable is never treated as
    /// "no data": that is how a person's whole history gets replaced by a blank
    /// one and then overwritten by the next save.
    enum LoadOutcome: Sendable {
        /// Opened, from the main file or from the backup.
        case loaded(MoneySnapshot)
        /// Nothing saved yet. A first run.
        case empty
        /// A file was there and could not be read. It has been kept under `keptAs`.
        case damaged(reason: String, keptAs: String?)
        /// A file written by a newer build. It is left exactly where it is: the
        /// records in it are fine, this build just can't read them, and writing
        /// over it would turn "update the app" into "your history is gone".
        case tooNew(version: Int)
    }

    static func load() -> LoadOutcome {
        load(from: directory)
    }

    /// Only an explicit file-not-found error is an empty store. Protected data
    /// and other I/O failures must never trigger first-run or backup replacement.
    static func load(from directory: URL) -> LoadOutcome {
        let main = directory.appending(path: "money.json")
        let backup = directory.appending(path: "money-backup.json")
        func read(_ url: URL) throws -> Data? {
            do { return try Data(contentsOf: url) }
            catch CocoaError.fileReadNoSuchFile { return nil }
            catch CocoaError.fileNoSuchFile { return nil }
        }
        do {
            guard let data = try read(main) else {
                guard let copy = try read(backup) else {
                    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                    if let damaged = files.first(where: { $0.lastPathComponent.hasPrefix("money-damaged-") && $0.pathExtension == "json" }) {
                        return .damaged(reason: "A recovery copy exists.", keptAs: damaged.lastPathComponent)
                    }
                    return .empty
                }
                return .loaded(try JSONDecoder().decode(MoneySnapshot.self, from: copy))
            }
            do {
                let snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: data)
                if let existing = try read(backup) {
                    do { _ = try JSONDecoder().decode(MoneySnapshot.self, from: existing) }
                    catch let error as TooNew { return .tooNew(version: error.version) }
                    catch { /* A valid main file can replace a corrupt backup. */ }
                }
                try? data.write(to: backup, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                return .loaded(snapshot)
            } catch let error as TooNew {
                return .tooNew(version: error.version)
            } catch {
                if let copy = try read(backup) {
                    // Never replace a newer or inaccessible backup with an empty store.
                    let snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: copy)
                    guard keepAside(data, in: directory) != nil else {
                        return .damaged(reason: error.localizedDescription, keptAs: nil)
                    }
                    return .loaded(snapshot)
                }
                return .damaged(reason: error.localizedDescription, keptAs: keepAside(data, in: directory))
            }
        } catch let error as TooNew {
            return .tooNew(version: error.version)
        } catch {
            return .damaged(reason: error.localizedDescription, keptAs: nil)
        }
    }

    /// Moves an unreadable file out of the way under a dated name and returns it.
    /// Nothing is ever deleted: it may be the only copy of someone's records.
    private static func keepAside(_ data: Data, in directory: URL) -> String? {
        let stamp = ISO8601DateFormatter().string(from: .now).replacing(":", with: "-")
        let name = "money-damaged-\(stamp)-\(UUID().uuidString).json"
        let url = directory.appending(path: name)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            try FileManager.default.removeItem(at: directory.appending(path: "money.json"))
            return name
        } catch {
            return nil
        }
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        try data.write(to: MoneySnapshot.fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Throws if a file is there and couldn't be removed; nothing saved counts as deleted.
    static func deleteSaved() throws {
        let damaged = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("money-damaged-") && $0.pathExtension == "json" }
        for url in damaged + [backupURL, fileURL] {
            do {
                try FileManager.default.removeItem(at: url)
            } catch CocoaError.fileNoSuchFile {
                continue
            }
        }
    }
}
