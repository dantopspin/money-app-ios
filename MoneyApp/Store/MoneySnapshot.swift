import Foundation

/// Everything the store saves to disk.
struct MoneySnapshot: Codable, Sendable {
static let currentVersion = 1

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

enum LoadOutcome: Sendable {
case loaded(MoneySnapshot)
case empty
case damaged(reason: String, keptAs: String?)
case tooNew(version: Int)
}

static func load() -> LoadOutcome {
let data: Data
do {
data = try Data(contentsOf: fileURL)
} catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
// No main file. The backup is still worth trying: a crash between
// removing and writing would otherwise lose everything.
return loadFromBackupIfPresent()
} catch {
// The main file exists (or could not be confirmed absent) and could not
// be read (e.g. file protection while locked). Never treat this as empty.
return .damaged(reason: error.localizedDescription, keptAs: nil)
}

do {
let snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: data)
switch loadFromBackupIfPresent() {
case .tooNew(let version): return .tooNew(version: version)
case .damaged: break // Preserve unreadable backups rather than overwrite them.
case .loaded, .empty:
    try? data.write(to: backupURL, options: [.atomic, .completeFileProtection])
}
return .loaded(snapshot)
} catch let tooNew as TooNew {
return .tooNew(version: tooNew.version)
} catch {
switch loadFromBackupIfPresent() {
case .loaded(let snapshot):
guard keepAside(data) != nil else { return .damaged(reason: error.localizedDescription, keptAs: nil) }
return .loaded(snapshot)
case .tooNew(let version):
return .tooNew(version: version)
case .empty, .damaged:
let kept = keepAside(data)
return .damaged(reason: error.localizedDescription, keptAs: kept)
}
}
}

private static func loadFromBackupIfPresent() -> LoadOutcome {
let backup: Data
do {
backup = try Data(contentsOf: backupURL)
} catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
do {
    if let copy = try recoveryCopies().first {
        return .damaged(reason: "A recovery copy exists.", keptAs: copy.lastPathComponent)
    }
    return .empty
} catch { return .damaged(reason: error.localizedDescription, keptAs: nil) }
} catch {
return .damaged(reason: error.localizedDescription, keptAs: nil)
}

do {
let snapshot = try JSONDecoder().decode(MoneySnapshot.self, from: backup)
return .loaded(snapshot)
} catch let tooNew as TooNew {
return .tooNew(version: tooNew.version)
} catch {
return .damaged(reason: error.localizedDescription, keptAs: nil)
}
}

private static func keepAside(_ data: Data) -> String? {
let stamp = ISO8601DateFormatter().string(from: .now).replacing(":", with: "-")
let name = "money-damaged-\(stamp)-\(UUID().uuidString).json"
let url = directory.appending(path: name)
do {
try data.write(to: url, options: [.atomic, .completeFileProtection])
try FileManager.default.removeItem(at: fileURL)
return name
} catch {
return nil
}
}

func save() throws {
let data = try JSONEncoder().encode(self)
try MoneySnapshot.writeEncoded(data)
}

static func writeEncoded(_ data: Data) throws {
try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
}

/// Throws if a file is there and couldn't be removed; nothing saved counts as deleted.
private static func recoveryCopies() throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).filter {
        $0.lastPathComponent.hasPrefix("money-damaged-") && $0.pathExtension == "json"
    }
}

static func deleteSaved() throws {
for url in try recoveryCopies() + [backupURL, fileURL] {
do {
try FileManager.default.removeItem(at: url)
} catch CocoaError.fileNoSuchFile {
continue
}
}
}
}
